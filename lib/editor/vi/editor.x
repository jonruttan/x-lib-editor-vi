; # x-lib-editor-vi -- the vi editor, as a library
;
; ## lib/editor/vi/editor.x -- vi, the editor
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's vi (editors/vi.c) is the spec -- its screen, its keys, its
; messages -- and its shape is kept: one buffer of bytes, every line ending in
; a newline, with the cursor, the top of the screen and every range an offset
; into it.  The buffer is editor/buffer's Buffer, and its undo editor/undo's
; Undo.  A motion is a search of that buffer, made by libc's memchr and
; strcspn through the FFI: a byte loop in x costs hundreds of objects a byte,
; a libc call two.  Offsets and counts are small integers, so their arithmetic
; rides the integer doors, which allocate nothing where the tower's + and <
; cost a hundred objects a call.
;
; The terminal is x's Term: raw mode with its signal keys left on, as busybox
; leaves them, and the window's size.  SIGWINCH and SIGTSTP are caught through
; Sys and answered while a key is waited for; SIGINT is the engine's.  Keys
; are read a byte at a time and decoded here as busybox's read_key decodes
; them: after an Escape, each further byte of a sequence must come within 50
; ms, so a lone Escape is a key of its own.  Where the bytes come from and where
; the screen goes are swappable, so a spec can type at the editor in bursts --
; the pause between two bursts outlasts the 50 ms -- send it signals between
; them, and read back what it drew.
;
; x has no automatic collect.  The editor sweeps after drawing the screen, once
; the objects live have grown a set amount since the last sweep: a collect
; walks the whole heap, ~6 ms, whatever a key left (%vi-sweep-if-due!).

(module editor/vi/editor)

(import x/sys/file)
(import x/sys/opts)
(import x/repl/term)
(import editor/buffer buffer-find-newline buffer-newlines buffer-begin-line
  buffer-end-line buffer-next-line buffer-prev-line buffer-next-lines buffer-prev-lines
  buffer-count-lines buffer-plain-end buffer-lines-before)
(import editor/undo Undo)
(import editor/keys Keys)
(import editor/screen Pane pane-goto)
(import editor/vi/options Options)
(import editor/vi/optiontable Optiontable)
(import editor/vi/registers Registers)
(import editor/vi/marks Marks)
(import editor/vi/search Search)
(import editor/vi/files Files)
(import editor/vi/field Field)
(import editor/vi/text Text)
(import editor/vi/status Status status-due)
(import editor/vi/repeat Repeat repeat-next repeat-keep repeat-quiet?)
(import editor/vi/input Input)
(import editor/vi/typed Typed)
(import editor/vi/terminal Terminal)
(import editor/vi/keytable Keytable keytable-at kt-command kt-motion kt-repeats kt-jumps)
(import editor/vi/excommand Excommand)
(import editor/vi/extable Extable)
(import editor/vi/editing Editing ed-dot ed-count ed-mode ed-aim ed-keep-aim ed-error
  ed-began ed-replace-at ed-open ed-line)
(import editor/vi/view View view-top view-rows view-columns view-row view-column
  view-left view-drawn-left)
(import editor/vi/shown Shown shown-put shown-take shown-spaces shown-current?
  shown-drawn! shown-colours shown-end-at shown-end!)

; --- the platform's calls, under the names the editor uses ---------------------

(import x/core/doors str-byte-ref str-byte-len str-make ffi-dlsym ffi-dlopen ptr-call heap-collect)

(def byte-at str-byte-ref)
(def byte-len str-byte-len)
(def str-make-raw str-make)
(def cu-heap-collect heap-collect)
(def cu-ptr-call ptr-call)
(def cu-string-type (Type named STRING))
(def cvt (prim-ref (lit convert) (lit to)))
(def set-first! %set-first!)
(def string-append (fn (_ . ss) (%str-concat ss)))
(def string=? (fn (_ a b) (str=? a b)))
(def length (fn (_ l) (List length l)))
(def map (fn (_ f l) (List map f l)))
(def filter (fn (_ p l) (List filter p l)))
(def reverse (fn (_ l) (List reverse l)))
; any number of lists: List append takes two
(def append
  (fn (_ a b . more)
    (if (null? more) (List append a b)
      (List fold (fn (_ acc l) (List append acc l)) (List append a b) more))))

(def sys-getenv (fn (_ n) (Sys getenv n)))
(def sys-getuid (fn (_) (Sys getuid)))
(def sys-kill (fn (_ pid sig) (Sys kill pid sig)))

; libc's NAME as a pointer, looked up once a process
(def %vi-libc-syms (list ()))
(def cu-libc-sym
  (fn (_ name)
    (let ((hit (List find (fn (_ e) (str=? (first e) name)) (first %vi-libc-syms))))
      (if (null? hit)
        (let ((p (ffi-dlsym (ffi-dlopen () 1) name)))
          (do (set-first! %vi-libc-syms (pair (pair name p) (first %vi-libc-syms)))
              p))
        (rest hit)))))

; an Err's label, or its tag where the platform names it so
(def cu-err-label
  (guard (_ (fn (_ e) (Err tag e)))
    (do (Err label "probe")
        (fn (_ e) (Err label e)))))

(def file-close (fn (_ fd) (File close fd)))
(def file-exists? (fn (_ path) (File exists? path)))
(def file-open-read (fn (_ path) (File open path (lit rdonly))))
(def file-read-all (fn (_ path) (File read-all path)))
(def file-truncate (fn (_ fd n) (File truncate fd n)))
(def file-unlink (fn (_ path) (File unlink path)))
(def file-write (fn (_ fd s) (File write fd s (byte-len s))))
; PATH's metadata as File stat gives it, or nil where it cannot be read
(def file-stat-full (fn (_ path) (guard (_ ()) (File stat path))))
(def cu-stat-get
  (fn (_ st key)
    (let ((e (Assoc entry key st)))
      (if (null? e) 0 (rest e)))))

; OPENER's fd for PATH, or the io Err it failed with, read from errno straight
; after the open
(def file-open-or-err
  (fn (_ opener path)
    (let ((fd (opener path)))
      (if (>= fd 0) fd (Err from-errno (Err errno-of fd) (lit open) path)))))
; the errno an io Err names, as a symbol: enoent, eacces
(def file-err-sym (fn (_ e) (Assoc get (lit sym) (e data))))
; what follows the first ": " in an io Err's message, or the message
(def file-err-text
  (fn (_ e)
    (let ((m (e msg)) (k (Str8 index-of ": " (e msg))))
      (if (null? k) m (Str8 sub (+ k 2) (- (Str8 length m) (+ k 2)) m)))))

; x.sh parks the user's terminal on fd 3 while the boot stream holds fd 0:
; it is taken back, once
(def %vi-stdin-moved (list #f))
(def cu-stdin-to-command!
  (fn (_)
    (if (first %vi-stdin-moved) ()
      (do (set-first! %vi-stdin-moved #t)
          (if (< (Sys dup2 3 0) 0) () (Sys close 3))))))

; the options, as busybox's getopt32 string "c:*HhR" has them: -c may be given
; again
(def %vi-options
  (Opts declare "vi" "[-c CMD] [-R] [-H] [FILE]..."
    "Edit FILE"
    (list
      (Opts arg "-c" "CMD" "Initial command to run ($EXINIT and ~/.exrc also available)")
      (Opts flag "-R" "Read-only")
      (Opts flag "-H" "List available features")
      (Opts hidden (Opts flag "-h" "")))))
(def %vi-parse (fn (_ argv) (Opts parse (Opts flags %vi-options) (Opts valued %vi-options) argv)))
(def %vi-usage (fn (_) (do (file-write 2 (Opts usage %vi-options)) 1)))

; --- doors ------------------------------------------------------------------

(import x/core/doors int+ int- int* int/ int% int< int& str-byte-sub str->ptr ptr->int ptr-set! obj-ref obj-set!)
(def vi+ int+)
(def vi- int-)
(def %vi* int*)
(def vi/ int/)
(def vi% int%)
(def vi< int<)
(def vi& int&)
(def vi-bsub str-byte-sub)
(def vi-str->ptr str->ptr)
(def vi-ptr-set! ptr-set!)

(def vi-min (fn (_ a b) (if (vi< a b) a b)))
(def vi-max (fn (_ a b) (if (vi< a b) b a)))

; a control key, from its letter: the letter's low five bits, so ^D is 4.
; Bytes compare with characters by value, #\/ as 47.
(def %vi-ctrl (fn (_ c) (vi& c 31)))

; C from LO to HI, both in
(def vi-in? (fn (_ c lo hi) (if (vi< c lo) #f (if (vi< hi c) #f #t))))

; libc's entry points, looked up at the start of each run: a handle is a fact
; of the process, and a state image is written by another one
(def %vi-c-poll ())
(def %vi-c-access ())
(def %vi-c-system ())

(def %vi-resolve!
  (fn (_)
    (set! %vi-c-poll (cu-libc-sym "poll"))
    (set! %vi-c-access (cu-libc-sym "access"))
    (set! %vi-c-system (cu-libc-sym "system"))))

; --- the terminal's words ---------------------------------------------------

(def %vi-esc (bytes->str (list 27)))
(def %vi-bell (Pane bell))

; the bytes a screen line shows as something other than themselves: the
; controls, which show as ^X or a tab's spaces, and the bytes past 0x7F, which
; show as a dot.  strcspn stops at the first of them -- a line's newline is
; one -- or at the NUL past the buffer's room, and a row is cut at the end.
(def %vi-reject
  (bytes->str
    (List append (List range 1 32) (pair 127 (List range 128 256)))))

; --- the editor's state, busybox's globals ----------------------------------

; the run's text and its undo, editor/vi/text; made as each run starts, a
; Buffer holding its block's address, which a state image can not carry
(def %vi-txt Text)
(def %vi-text "")           ; the buffer's block, read a byte at a time
(def %vi-end 0)             ; the bytes of text in it
; the part of the text the screen is over, made as a run starts, and its
; cells, whose slots are read and set where they are used
(def %vi-view View)
(def %vi-vw ())
; the cursor, the count, the mode and what a command leaves for the next, made as
; a run starts, and its cells, read and set where they are used
(def %vi-edit Editing)
(def %vi-ed ())
; what each key does, the cells of the run's Keytable, asked on every key
(def %vi-kt ())
; what each colon command does, the run's Extable
(def %vi-commands Extable)
; what :set knows of each option, the run's Optiontable
(def %vi-option-table Optiontable)
; what the screen shows and the output not yet written, made as a run
; starts, and its cells, which the refresh reads on every key
(def %vi-scr Shown)
(def %vi-sc ())

; --- the text ---------------------------------------------------------------

; The text is the run's Text.  A send costs hundreds of objects, and the
; redraw reads the text, its newlines and the change count on every key, so
; vi keeps them: each change answers the view taken after it, the change
; count with it, and each push answers the count.  A byte typed and a string
; put in are one send each, recorded and put in together.  The line walks are
; the Buffer's functions, called on the kept view.
(def %vi-taddr 0)
(def %vi-version 0)         ; the Buffer's change count, which the redraw asks every key
(def %vi-nls 0)             ; the text's newlines
(def %vi-mod 0)             ; the Undo's change count
(def %vi-sync! (fn (_) (%vi-take! (%vi-txt view))))
(def %vi-take!
  (fn (_ v)
    (set! %vi-text (first v))
    (set! %vi-taddr (first (rest v)))
    (set! %vi-end (first (rest (rest v))))
    (set! %vi-version (first (rest (rest (rest v)))))
    (set! %vi-nls (first (rest (rest (rest (rest v))))))
    (set! %vi-mod (first (rest (rest (rest (rest (rest v)))))))))

(def %vi-text-init!
  (fn (_)
    (%vi-take! (%vi-txt clear!))
    (obj-set! %vi-ed ed-dot 0)
    (obj-set! %vi-vw view-top 0)))

(def %vi-text-version (fn (_) %vi-version))
(def %vi-modified (fn (_) %vi-mod))
(def %vi-modified! (fn (_ n) (set! %vi-mod n) (%vi-txt modified! n)))

; busybox's text_hole_make: SIZE bytes of spaces opened at P
(def %vi-hole-make!
  (fn (_ p size) (%vi-take! (%vi-txt open! p size))))

; one byte of the text replaced, the newline count kept
(def %vi-byte-set!
  (fn (_ p b) (%vi-take! (%vi-txt byte-set! p b))))

; busybox's text_hole_delete: P through Q, both kept, answering where the text
; after them now starts; UNDO says how it may be undone.  The count drops by
; one here and comes back when the bytes go, so only the record counts.
(def %vi-hole-delete!
  (fn (_ p q undo)
    (%vi-undo-push-delete! p (vi+ (vi- q p) 1) undo)
    (if (%vi-txt closes? p q) () (%vi-modified! (vi- %vi-mod 1)))
    (def at (%vi-txt delete! p q))
    (%vi-sync!)
    at))

; the byte C put in at P, as busybox's stupid_insert: its caller records it
(def %vi-byte-insert!
  (fn (_ p c) (%vi-take! (%vi-txt insert-byte! p c))))

; --- lines ------------------------------------------------------------------

; the buffer's walks over vi's cached view of it, called as functions: a send
; on every motion costs hundreds of objects
(def %vi-find-nl (fn (_ a b) (buffer-find-newline %vi-taddr a b)))
(def %vi-newlines-in (fn (_ a b) (buffer-newlines %vi-taddr a b)))
(def %vi-begin-line (fn (_ p) (buffer-begin-line %vi-taddr p)))
(def %vi-end-line (fn (_ p) (buffer-end-line %vi-taddr %vi-end p)))
(def %vi-prev-line (fn (_ p) (buffer-prev-line %vi-text %vi-taddr p)))
(def %vi-next-line (fn (_ p) (buffer-next-line %vi-text %vi-taddr %vi-end p)))
(def %vi-next-lines (fn (_ p n) (buffer-next-lines %vi-text %vi-taddr %vi-end p n)))
(def %vi-prev-lines (fn (_ p n) (buffer-prev-lines %vi-text %vi-taddr p n)))
(def %vi-count-lines (fn (_ start stop) (buffer-count-lines %vi-taddr %vi-end start stop)))
; the newlines before P, counted from the place asked last on the kept view;
; the status line asks on every key, so the Text is asked only once the text
; has changed since
(def %vi-lc-version -1)
(def %vi-lc-pos 0)
(def %vi-lc-n 0)
(def %vi-lines-before
  (fn (_ p)
    (def k
      (if (= %vi-lc-version %vi-version)
        (buffer-lines-before %vi-taddr %vi-lc-pos %vi-lc-n p)
        (%vi-txt lines-before p)))
    (set! %vi-lc-version %vi-version)
    (set! %vi-lc-pos p)
    (set! %vi-lc-n k)
    k))
(def %vi-find-line (fn (_ li) (%vi-txt find-line li)))


(def %vi-end-screen
  (fn (_)
    (def v (%vi-text-version))
    (def at (shown-end-at %vi-sc v (obj-ref %vi-vw view-top) (obj-ref %vi-vw view-rows)))
    (if (= at -1)
      (shown-end! %vi-sc
        (%vi-end-line (%vi-next-lines (obj-ref %vi-vw view-top) (vi- (obj-ref %vi-vw view-rows) 2)))
        v (obj-ref %vi-vw view-top) (obj-ref %vi-vw view-rows))
      at)))
; where the last row's line ends, kept in the Shown for the text, top and
; rows it was walked for: the cursor's sync asks every key

; --- columns ----------------------------------------------------------------

(def %vi-next-tabstop
  (fn (_ col)
    (def ts (%vi-opts tabstop))
    (vi+ col (vi- (vi- ts 1) (vi% col ts)))))

; the column after the byte C shown at column CO
(def %vi-next-column
  (fn (_ c co)
    (match
      ((= c #\tab) (vi+ (%vi-next-tabstop co) 1))
      ((vi< c #\space) (vi+ co 2))
      ((= c #\delete) (vi+ co 2))
      (#t (vi+ co 1)))))

; where the bytes shown as themselves end, from A on
(def %vi-plain-end
  (fn (_ a)
    (buffer-plain-end %vi-taddr a %vi-reject)))

; the column after the bytes [A, P), from column CO
(def %vi-columns-over
  (fn (self a p co)
    (def q (%vi-plain-end a))
    (if (vi< q p)
      (self (vi+ q 1) p
        (%vi-next-column (byte-at %vi-text q) (vi+ co (vi- q a))))
      (vi+ co (vi- p a)))))

(def %vi-get-column
  (fn (_ p) (%vi-columns-over (%vi-begin-line p) p 0)))

; busybox's move_to_col: the byte of P's line that covers column L, or the
; line's newline
(def %vi-move-to-col
  (fn (_ p l) (%vi-col-walk (%vi-begin-line p) 0 (vi-max l 0))))

(def %vi-col-walk
  (fn (self a co l)
    (def q (%vi-plain-end a))
    (match
      ((vi< l (vi+ co (vi- q a))) (vi+ a (vi- l co)))
      ((vi< q %vi-end) (%vi-col-special self q (vi+ co (vi- q a)) l))
      (#t (vi- %vi-end 1)))))

(def %vi-col-special
  (fn (_ walk q co l)
    (def c (byte-at %vi-text q))
    (def next (%vi-next-column c co))
    (match
      ((= c #\newline) q)
      ((vi< l next) q)
      (#t (walk (vi+ q 1) next l)))))

; --- output -----------------------------------------------------------------

; what vi runs on, given by the host before a run starts: the terminal, or for a
; spec a script
(def %vi-term Terminal)
; the variables a spec's vi sees, ((NAME . VALUE) ...), so it never reads the
; process's
(def %vi-typed-env ())
(def %vi-env-ref
  (fn (self n env)
    (match
      ((null? env) ())
      ((string=? n (first (first env))) (rest (first env)))
      (#t (self n (rest env))))))
(def %vi-put (fn (_ s) (shown-put %vi-sc s)))
(def %vi-flush!
  (fn (_)
    (def s (shown-take %vi-sc))
    (if (null? s) () (%vi-term write s))))

; The screen is editor/screen's Pane, ROWS by COLUMNS from the corner
; (%vi-p-top, %vi-p-left): vi's rows and columns count from there.  Its
; escapes go into the output above.
(def %vi-pane Pane)
(def %vi-p-top 0)
(def %vi-p-left 0)

(def %vi-place-cursor
  (fn (_ row col)
    (%vi-put (pane-goto %vi-p-top %vi-p-left (obj-ref %vi-vw view-rows) (obj-ref %vi-vw view-columns) row col))))

; N in decimal, by the integer doors: the general number's arithmetic
; allocates at every step, and this runs several times a key
(def %vi-num->str
  (fn (_ n)
    (match
      ((vi< n 0) (bytes->str (pair 45 (%vi-digit-list (vi- 0 n) ()))))
      ((vi< n 10) (bytes->str (list (vi+ n 48))))
      (#t (bytes->str (%vi-digit-list n ()))))))
(def %vi-digit-list
  (fn (self n acc)
    (if (= n 0) acc
      (self (vi/ n 10) (pair (vi+ (vi% n 10) 48) acc)))))

(def %vi-bottom-clear
  (fn (_)
    (%vi-place-cursor (vi- (obj-ref %vi-vw view-rows) 1) 0)
    (%vi-put (%vi-pane clear-eol (vi- (obj-ref %vi-vw view-rows) 1) 0))))

(def %vi-indicate-error
  (fn (_)
    (obj-set! %vi-ed ed-error #t)
    (if (%vi-opt? %vi-fl) (%vi-flash 10) (%vi-put %vi-bell))))

(def %vi-spaces
  (fn (_ n) (shown-spaces %vi-sc n)))

; --- the screen -------------------------------------------------------------

; busybox's new_screen: blank rows, each after the first marked as past the
; text, ROWS - 1 of them
(def %vi-new-screen!
  (fn (_)
    (def rows (%vi-scr new! (obj-ref %vi-vw view-rows) (obj-ref %vi-vw view-columns)))
    (%vi-pane resize! (obj-ref %vi-vw view-rows) (obj-ref %vi-vw view-columns))
    (%vi-pane reset! rows)))

(def %vi-screen-erase!
  (fn (_) (%vi-pane reset! (%vi-scr erase! (obj-ref %vi-vw view-rows) (obj-ref %vi-vw view-columns)))))

; busybox's format_line: the row the line at SRC shows, COLUMNS wide, from
; the View's left column; a row past the text shows a ~
(def %vi-format-line
  (fn (_ src)
    (def left (obj-ref %vi-vw view-left))
    (def columns (obj-ref %vi-vw view-columns))
    (def shown
      (if (vi< src %vi-end)
        (%vi-shown src (vi+ left columns))
        "~"))
    (def len (byte-len shown))
    (def row
      (if (vi< left len)
        (vi-bsub shown left (vi-min columns (vi- len left)))
        ""))
    (def short (vi- columns (byte-len row)))
    (if (vi< 0 short) (string-append row (%vi-spaces short)) row)))

; the line at SRC as shown, until it reaches column LIM
(def %vi-shown
  (fn (_ src lim)
    (def pieces (%vi-shown-from src 0 lim ()))
    (if (null? (rest pieces)) (first pieces) (%str-concat (reverse pieces)))))

(def %vi-shown-from
  (fn (self a co lim acc)
    (def q (vi-min (%vi-plain-end a) %vi-end))
    (def n (vi-min (vi- q a) (vi- lim co)))
    (def acc2 (if (vi< 0 n) (pair (vi-bsub %vi-text a n) acc) acc))
    (def co2 (vi+ co n))
    (match
      ((vi< co2 lim) (%vi-shown-special self q co2 lim acc2))
      ((null? acc2) (list ""))
      (#t acc2))))

(def %vi-shown-special
  (fn (_ walk q co lim acc)
    (def c (byte-at %vi-text q))
    (match
      ((= c #\newline) (if (null? acc) (list "") acc))
      ((if (vi< q %vi-end) #f #t) (if (null? acc) (list "") acc))
      (#t (walk (vi+ q 1) (%vi-next-column c co) lim
            (pair (%vi-shown-byte c co) acc))))))

; how the byte C at column CO shows
(def %vi-shown-byte
  (fn (_ c co)
    (match
      ((= c #\tab) (%vi-spaces (vi- (%vi-next-column c co) co)))
      ((= c #\delete) "^?")
      ((vi< c #\space) (string-append "^" (bytes->str (list (vi+ c #\@)))))
      (#t "."))))

; busybox's sync_cursor: the top of the screen and the left offset moved so D
; shows, then D's row and column
(def %vi-sync-cursor!
  (fn (_ d)
    (def beg (%vi-begin-line d))
    (if (vi< beg (obj-ref %vi-vw view-top))
      (%vi-scroll-up-to! beg (%vi-count-lines beg (obj-ref %vi-vw view-top)))
      (%vi-scroll-down-to! beg (%vi-end-screen)))
    (obj-set! %vi-vw view-row (%vi-row-of beg (obj-ref %vi-vw view-top) 0))
    (def co (%vi-cursor-column d beg))
    (if (vi< co (obj-ref %vi-vw view-left)) (obj-set! %vi-vw view-left co) ())
    (if (vi< co (vi+ (obj-ref %vi-vw view-columns) (obj-ref %vi-vw view-left))) ()
      (obj-set! %vi-vw view-left (vi+ (vi- co (obj-ref %vi-vw view-columns)) 1)))
    (if (if (= d beg) (= (byte-at %vi-text d) #\tab) #f) (obj-set! %vi-vw view-left 0) ())
    (obj-set! %vi-vw view-column (vi- co (obj-ref %vi-vw view-left)))))

(def %vi-scroll-up-to!
  (fn (_ beg cnt)
    (obj-set! %vi-vw view-top beg)
    (def half (vi/ (vi- (obj-ref %vi-vw view-rows) 1) 2))
    (if (vi< half cnt)
      (obj-set! %vi-vw view-top (%vi-prev-lines (obj-ref %vi-vw view-top) half))
      ())))

(def %vi-scroll-down-to!
  (fn (_ beg end-scr)
    (if (vi< end-scr beg)
      (%vi-scroll-down-by! beg (%vi-count-lines end-scr beg))
      ())))

(def %vi-scroll-down-by!
  (fn (_ beg cnt)
    (if (vi< (vi/ (vi- (obj-ref %vi-vw view-rows) 1) 2) cnt)
      (%vi-scroll-up-to! beg cnt)
      (obj-set! %vi-vw view-top (%vi-next-lines (obj-ref %vi-vw view-top) (vi- cnt 1))))))

(def %vi-row-of
  (fn (self beg tp ro)
    (match
      ((= tp beg) ro)
      ((vi< ro (vi- (obj-ref %vi-vw view-rows) 2)) (self beg (%vi-next-line tp) (vi+ ro 1)))
      (#t (vi+ ro 1)))))

; the column the cursor shows at on the byte D: a byte's last cell, where a
; newline shows none and an insert before a tab sits on its first
(def %vi-cursor-column
  (fn (_ d beg)
    (def c (byte-at %vi-text d))
    (def start (%vi-columns-over beg d 0))
    (match
      ((= c #\newline) start)
      ((if (= c #\tab) (if (= (obj-ref %vi-ed ed-mode) 0) #f (vi< beg d)) #f) start)
      (#t (vi- (%vi-next-column c start) 1)))))

; busybox's refresh: each row that differs from what the screen shows is
; written again, and the cursor put on the dot.  The rows are not formatted
; again when nothing they show from can have changed since the last refresh
; drew them: the text, the top of the screen, the left offset, the tab stop,
; and the rows themselves, which a redraw or an erase replaces.  Busybox
; formats every row and finds them the same; the bytes written are the same.
; With the option syntax set, lib/editor/vi/syntax.x draws the rows with their
; colours, and turning it on or off, or a new theme, draws them all again.
(def %vi-refresh!
  (fn (_ full?)
    (def sy (%vi-syntax))
    (def toggled (%vi-colours-stale? sy))
    (def full (if (%vi-window-check full?) #t toggled))
    (%vi-sync-cursor! (obj-ref %vi-ed ed-dot))
    (def moved (if (= (obj-ref %vi-vw view-left) (obj-ref %vi-vw view-drawn-left)) #f #t))
    (if (%vi-rows-current? (if full #t moved)) ()
      (let ((rc (if (null? sy)
                  (pair (%vi-format-rows (obj-ref %vi-vw view-top) 0 ()) ())
                  (%vi-format-rows-sy sy))))
        (%vi-put (%vi-pane draw! (first rc) (rest rc) (if full #t moved)))
        (shown-drawn! %vi-sc (first rc) (rest rc)
          (%vi-text-version) (obj-ref %vi-vw view-top) (%vi-opts tabstop)
          (if (null? sy) #f (Theme current)))))
    (%vi-place-cursor (obj-ref %vi-vw view-row) (obj-ref %vi-vw view-column))
    (if (obj-ref %vi-ed ed-keep-aim) () (obj-set! %vi-ed ed-aim (vi+ (obj-ref %vi-vw view-column) (obj-ref %vi-vw view-left))))
    (obj-set! %vi-vw view-drawn-left (obj-ref %vi-vw view-left))))

(def %vi-rows-current?
  (fn (_ force)
    (if force #f
      (shown-current? %vi-sc
        (%vi-text-version) (obj-ref %vi-vw view-top) (%vi-opts tabstop)))))

; the rows the screen shows from the line at TP, all but the bottom one
(def %vi-format-rows
  (fn (self tp li acc)
    (if (vi< li (vi- (obj-ref %vi-vw view-rows) 1))
      (self (%vi-row-next tp) (vi+ li 1) (pair (%vi-format-line tp) acc))
      (reverse acc))))

(def %vi-row-next
  (fn (_ tp)
    (if (vi< tp %vi-end)
      (vi+ (%vi-row-end (%vi-find-nl tp %vi-end)) 1)
      tp)))
(def %vi-row-end (fn (_ at) (if (= at -1) (vi- %vi-end 1) at)))

; busybox's query_screen_dimensions: the window's size, where $LINES and
; $COLUMNS override what the terminal says and a size under 2 is 24 by 80.
; Answers whether the size is a guess: the terminal said nothing and neither
; variable is set.
(def %vi-query-dims!
  (fn (_)
    (def window (%vi-term window))
    (def m (first window))
    (def lines (first (rest window)))
    (def cols (first (rest (rest window))))
    (obj-set! %vi-vw view-rows (vi-min (vi-dim (if (null? m) 0 (rest m)) lines 24) 4096))
    (obj-set! %vi-vw view-columns (vi-min (vi-dim (if (null? m) 0 (first m)) cols 80) 4096))
    (if (null? m) (if (null? lines) (null? cols) #f) #f)))

; busybox's wh_helper: the variable's number over the terminal's, the default
; for one under 2 or past 29999
(def vi-dim
  (fn (_ measured var dflt)
    (def v (if (null? var) measured (%vi-atoi var)))
    (if (if (vi< 1 v) (vi< v 30000) #f) v dflt)))

; atoi: blanks, a sign, then digits as far as they go
(def %vi-atoi
  (fn (_ s)
    (def i (%vi-skip-blanks 0 s))
    (def sign (if (vi< i (byte-len s)) (byte-at s i) 0))
    (def neg? (= sign #\-))
    (def j (if (if neg? #t (= sign #\+)) (vi+ i 1) i))
    (def n (vi-num-from s j (%vi-digits-end j s) 0))
    (if neg? (vi- 0 n) n)))

; set when the size was asked of the terminal: busybox's refresh then
; measures no more, though SIGWINCH still does
(def %vi-rowcol-error #f)

; busybox's refresh: the window measured again, and a change of size redraws
; it all
(def %vi-window-check
  (fn (_ full?)
    (def cols (obj-ref %vi-vw view-columns))
    (def rows (obj-ref %vi-vw view-rows))
    (if %vi-rowcol-error () (%vi-query-dims!))
    (if (if (= cols (obj-ref %vi-vw view-columns)) (= rows (obj-ref %vi-vw view-rows)) #f) full?
      (do (%vi-new-screen!) #t))))

; busybox's ask: the cursor sent past the bottom corner and its position
; asked for; a reply within 100 ms is the size, and any other key is lost
(def %vi-ask-terminal!
  (fn (_)
    (%vi-put (string-append %vi-esc "[999;999H" %vi-esc "[6n"))
    (%vi-flush!)
    (def k (if (%vi-in within? 100) (%vi-in key) ()))
    (if (if (null? k) #f (= k %vi-key-cursor-pos))
      (do (obj-set! %vi-vw view-rows (vi-min (first (%vi-in cursor-reply)) 4096))
          (obj-set! %vi-vw view-columns (vi-min (rest (%vi-in cursor-reply)) 4096)))
      ())))

(def %vi-redraw!
  (fn (_ full?)
    (%vi-put (%vi-pane clear))
    (%vi-screen-erase!)
    (%vi-stat stale!)
    (%vi-refresh! full?)
    (%vi-show-status-line!)))

; --- the status line --------------------------------------------------------

; the run's bottom line, editor/vi/status; made as the run starts
(def %vi-stat Status)
(def %vi-stat-cells ())       ; its cells, read on every key with no send

; a message for the bottom line, plain or in reverse video
(def %vi-status-line! (fn (_ s) (%vi-stat message! s)))
(def %vi-status-line-bold! (fn (_ s) (%vi-stat bold! s)))

; busybox's format_edit_status: the mode, the file, where the cursor is
(def %vi-edit-status
  (fn (_)
    (def eol (%vi-end-line (obj-ref %vi-ed ed-dot)))
    (def cur (%vi-lines-before (vi+ eol 1)))
    (def before (if (= (byte-at %vi-text eol) #\newline) (vi- cur 1) cur))
    (def tot (vi- (vi+ cur (vi- %vi-nls before)) 1))
    (def s
      (string-append
        (vi-bsub "-IR-" (vi% (obj-ref %vi-ed ed-mode) 4) 1) " "
        (%vi-files label)
        (if (= (%vi-modified) 0) "" " [Modified]")
        " " (%vi-num->str (if (vi< 0 tot) cur 0))
        "/" (%vi-num->str (if (vi< 0 tot) tot 0))
        " " (%vi-num->str (if (vi< 0 tot) (vi/ (%vi* 100 cur) tot) 100))
        "%"))
    (def most (vi-min (obj-ref %vi-vw view-columns) 199))
    (if (vi< most (byte-len s)) (vi-bsub s 0 most) s)))

; busybox's show_status_line: a waiting message, or the edit status when its
; checksum changed -- busybox's bufsum, the sum of its bytes, so two statuses
; that sum the same, like "15/30 50%" and "11/30 36%", leave the old one up; a
; message too wide for the line waits for a Return.  status-due says which, on
; the Status's cells, with no send.
(def %vi-show-status-line!
  (fn (_)
    (def d (status-due %vi-stat-cells %vi-edit-status (obj-ref %vi-vw view-columns)))
    (if (null? d) () (%vi-status-drawn! d))
    (%vi-flush!)))

; D is what Status due answered: the text to draw, or a list of it when it is
; a message wider than the screen, which waits for a Return.  It is shown
; once: busybox's redraw shows it again and waits again, for every Return, so
; its vi never gets back to taking commands.  In a field it is cut to the
; rectangle instead, and nothing is waited for.
(def %vi-status-drawn!
  (fn (_ d)
    (def waits? (if (pair? d) (not (%vi-field?)) #f))
    (%vi-bottom-clear)
    (%vi-put
      (match
        ((not (pair? d)) d)
        (waits? (first d))
        (#t (%vi-status-cut (first d) (%vi-stat bottom)))))
    (if waits? (%vi-hit-return (%vi-stat bottom)) ())
    (%vi-place-cursor (obj-ref %vi-vw view-row) (obj-ref %vi-vw view-column))))

; the message S, drawn as OUT, as much of it as the bottom line holds
(def %vi-status-cut
  (fn (_ out s)
    (def cut (vi-bsub s 0 (vi-min (byte-len s) (obj-ref %vi-vw view-columns))))
    (if (= (byte-len out) (byte-len s)) cut (Pane reverse cut))))

(def %vi-hit-return
  (fn (_ s)
    (%vi-stat bottom! (string-append s "[Hit return to continue]"))
    (%vi-put (Pane reverse "[Hit return to continue]"))
    (%vi-until-return)
    (%vi-redraw! #t)))

(def %vi-until-return
  (fn (self)
    (def c (%vi-get-one-char))
    (if (if (= c #\newline) #t (= c #\return)) () (self))))

; busybox's print_literal: S with its controls spelled ^X
(def %vi-literal
  (fn (_ s)
    (if (= (byte-len s) 0) "(NULL)"
      (%str-concat (reverse (%vi-literal-from s 0 ()))))))

(def %vi-literal-from
  (fn (self s i acc)
    (if (vi< i (byte-len s))
      (self s (vi+ i 1) (pair (%vi-literal-byte (vi& (byte-at s i) 255)) acc))
      acc)))

(def %vi-literal-byte
  (fn (_ c)
    (match
      ((= c #\delete) "^?")
      ((vi< c #\space) (string-append "^" (bytes->str (list (vi+ c #\@)))))
      ((vi< #\delete c) "?")
      (#t (bytes->str (list c))))))

(def %vi-not-implemented
  (fn (_ s)
    (%vi-status-line-bold! (string-append "'" (%vi-literal s) "' is not implemented"))))

; --- keys -------------------------------------------------------------------

; the keys vi is given, an Input over the terminal's bytes or a script's, made at
; the start of each run; the output waiting is written before a read blocks
(def %vi-in Input)
(def %vi-input!
  (fn (_ read ready?)
    (set! %vi-in (Input make (fn (_) (%vi-flush!) (read)) ready?))))

; the Field while Vi edit runs, when the text is a program's and not a file's;
; else the class
(def %vi-field Field)
(def %vi-field? (fn (_) (not (eq? %vi-field Field))))

; the screen, made at the start of each run: the Pane's colours are this run's,
; and its rectangle the field's, or the whole terminal
(def %vi-pane-make!
  (fn (_)
    (def rect (if (not (%vi-field?)) () (%vi-field rect)))
    (set! %vi-pane ((Pane make rect) colour! %vi-cell-sgr))
    (set! %vi-p-top (if (null? rect) 0 (first rect)))
    (set! %vi-p-left (if (null? rect) 0 (first (rest rect))))))

; busybox's key codes
(def vi-key-up (Keys up))
(def vi-key-down (Keys down))
(def %vi-key-right (Keys right))
(def %vi-key-left (Keys left))
(def vi-key-home (Keys home))
(def vi-key-end (Keys end))
(def %vi-key-insert (Keys insert))
(def %vi-key-delete (Keys delete))
(def vi-key-page-up (Keys page-up))
(def vi-key-page-down (Keys page-down))
(def %vi-key-cursor-pos (Keys cursor-report))
(def vi-sequences (Keys sequences))

(def %vi-list->str (fn (_ l) (if (null? l) "" (bytes->str l))))

; busybox's readit: a key, or the editor ends when the input does.
; busybox's get_one_char: a key . replays first, as it was kept; else one
; read, and kept for . while a command that changes the text is typed
(def %vi-get-one-char
  (fn (_)
    (def q (repeat-next %vi-reps-cells))
    (if (null? q) (%vi-read-one-char) q)))

(def %vi-read-one-char
  (fn (_)
    (def c (%vi-in key))
    (match
      ((null? c) (Err raise (lit vi-eof) "vi: can't read user input" ()))
      (#t (repeat-keep %vi-reps-cells c)))))

; busybox's SIGWINCH and SIGTSTP handlers, run while a key is waited for,
; which is where vi spends its time.  ^C is SIGINT, which the engine turns
; into a raise at the next step, wherever vi is (%vi-caught).  ARRIVED? is the
; terminal's: whether a signal, 'winch or 'tstp, came since it was last asked.
(def %vi-signals!
  (fn (_ arrived?)
    (if (arrived? (lit winch)) (%vi-winched!) ())
    (if (arrived? (lit tstp)) (%vi-suspend!) ())))

; busybox's winch_handler: the window measured, asked of the terminal or not,
; and all of the screen drawn at its size
(def %vi-winched!
  (fn (_)
    (%vi-query-dims!)
    (%vi-new-screen!)
    (%vi-redraw! #t)
    (%vi-flush!)))

; busybox's tstp_handler: the terminal given back and the process stopped;
; once continued, the terminal raw again and all of the screen drawn.
; SIGTTOU is ignored first, as the terminal is set from what may by then be
; the background.
(def %vi-suspend!
  (fn (_)
    (Sys signal (Sys sigttou) (Sys sig-ign))
    (%vi-bottom-clear)
    (%vi-flush!)
    (%vi-term cooked!)
    (%vi-term stop!)
    (%vi-term raw!)
    (%vi-stat stale!)
    (%vi-redraw! #t)
    (%vi-flush!)))

; busybox's get_input_line: PROMPT on the bottom line and a line typed after
; it, ended by Return or Escape; backing up past the prompt ends it empty
(def %vi-get-input-line
  (fn (_ prompt)
    (%vi-stat stale!)
    (%vi-bottom-clear)
    (%vi-put prompt)
    (def line (%vi-input-from (reverse (%vi-bytes-of prompt 0))))
    (%vi-stat bottom! line)
    (%vi-refresh! #f)
    line))

(def %vi-bytes-of
  (fn (self s i)
    (if (vi< i (byte-len s))
      (pair (vi& (byte-at s i) 255) (self s (vi+ i 1)))
      ())))

; the line so far is ACC, its bytes last first
(def %vi-input-from
  (fn (self acc)
    (def c (%vi-get-one-char))
    (match
      ((if (= c #\newline) #t (if (= c #\return) #t (= c #\escape))) (%vi-list->str (reverse acc)))
      ((if (= c #\backspace) #t (= c #\delete)) (%vi-input-back self (rest acc)))
      ((if (vi< 0 c) (vi< c 256) #f)
        (do (%vi-input-put! c (pair c acc)) (self (pair c acc))))
      (#t (self acc)))))

; C typed at the end of the line, ACC with it
(def %vi-input-put!
  (fn (_ c acc)
    (if (not (%vi-field?)) (%vi-put (bytes->str (list c)))
      (if (vi< (List length acc) (obj-ref %vi-vw view-columns)) (%vi-put (bytes->str (list c)))
        (do (%vi-bottom-clear) (%vi-put (%vi-input-tail acc)))))))

; the line as the bottom row shows it: all of it, or in a field the end of one
; too wide for the rectangle
(def %vi-input-tail
  (fn (_ acc)
    (def s (bytes->str (reverse acc)))
    (def over
      (if (not (%vi-field?)) 0
        (vi-max 0 (vi+ (vi- (byte-len s) (obj-ref %vi-vw view-columns)) 1))))
    (vi-bsub s over (vi- (byte-len s) over))))

(def %vi-input-back
  (fn (_ again acc)
    (%vi-bottom-clear)
    (if (null? acc) ""
      (do (%vi-put (%vi-input-tail acc)) (again acc)))))

; --- editing ----------------------------------------------------------------

(def %vi-dot-left!
  (fn (_)
    (%vi-undo-queue-commit!)
    (if (if (vi< 0 (obj-ref %vi-ed ed-dot)) (if (= (byte-at %vi-text (vi- (obj-ref %vi-ed ed-dot) 1)) #\newline) #f #t) #f)
      (obj-set! %vi-ed ed-dot (vi- (obj-ref %vi-ed ed-dot) 1))
      ())))

(def %vi-dot-right!
  (fn (_)
    (%vi-undo-queue-commit!)
    (if (if (vi< (obj-ref %vi-ed ed-dot) (vi- %vi-end 1)) (if (= (byte-at %vi-text (obj-ref %vi-ed ed-dot)) #\newline) #f #t) #f)
      (obj-set! %vi-ed ed-dot (vi+ (obj-ref %vi-ed ed-dot) 1))
      ())))

; each move ends a run of typing, as busybox's dot_* commit the undo queue
(def %vi-dot-begin!
  (fn (_) (%vi-undo-queue-commit!) (obj-set! %vi-ed ed-dot (%vi-begin-line (obj-ref %vi-ed ed-dot)))))
(def %vi-dot-end!
  (fn (_) (%vi-undo-queue-commit!) (obj-set! %vi-ed ed-dot (%vi-end-line (obj-ref %vi-ed ed-dot)))))
(def %vi-dot-next!
  (fn (_) (%vi-undo-queue-commit!) (obj-set! %vi-ed ed-dot (%vi-next-line (obj-ref %vi-ed ed-dot)))))
(def %vi-dot-prev!
  (fn (_) (%vi-undo-queue-commit!) (obj-set! %vi-ed ed-dot (%vi-prev-line (obj-ref %vi-ed ed-dot)))))

(def %vi-blank? (fn (_ c) (if (= c #\space) #t (= c #\tab))))
(def %vi-space?
  (fn (_ c)
    (match
      ((= c #\space) #t)
      ((vi< c #\tab) #f)
      (#t (if (vi< #\return c) #f #t)))))

(def %vi-dot-skip-over-ws!
  (fn (self)
    (def c (byte-at %vi-text (obj-ref %vi-ed ed-dot)))
    (if (if (%vi-space? c) (if (= c #\newline) #f (vi< (obj-ref %vi-ed ed-dot) (vi- %vi-end 1))) #f)
      (do (obj-set! %vi-ed ed-dot (vi+ (obj-ref %vi-ed ed-dot) 1)) (self))
      ())))

; busybox's bound_dot: P kept inside the text
(def %vi-bound-dot
  (fn (_ p)
    (match
      ((if (vi< p %vi-end) #f (vi< 0 %vi-end)) (do (%vi-indicate-error) (vi- %vi-end 1)))
      ((vi< p 0) (do (%vi-indicate-error) 0))
      (#t p))))

; busybox's char_insert: C typed at P, answering where the cursor goes; UNDO
; says how what it puts in may be undone
(def %vi-char-insert
  (fn (_ p c undo)
    (def bol (%vi-begin-line p))
    (match
      ((= c (%vi-ctrl #\V)) (%vi-indent-reset (%vi-insert-literal p undo)))
      ((= c #\escape)
        (%vi-indent-reset (%vi-strip-autoindent bol (%vi-insert-escape p) undo)))
      ((= c (%vi-ctrl #\D)) (%vi-dedent-kept (%vi-insert-dedent p) bol))
      ((if (= c #\tab) (%vi-opt? %vi-et) #f)
        (%vi-indent-reset (%vi-insert-expanded-tab p undo)))
      ((if (= c #\backspace) #t (= c #\delete)) (%vi-indent-reset (%vi-insert-backspace p)))
      (#t (%vi-insert-byte p (if (= c #\return) 10 c) undo)))))

; a byte in at P; then showmatch and autoindent may act on it.  A newline
; ends the run of typing the queue holds.
(def %vi-insert-byte
  (fn (_ p c undo)
    (if (= c #\newline) (%vi-undo-queue-commit!) ())
    (if (= undo %vi-allow-undo-queued) (set! %vi-queued #t) ())
    (%vi-take! (%vi-txt typed! p c undo))
    (%vi-after-insert (vi+ p 1) c undo)))

(def %vi-insert-literal
  (fn (_ p undo)
    (%vi-byte-insert! p 94)
    (%vi-refresh! #f)
    (%vi-byte-set! p (vi& (%vi-get-one-char) 255))
    (%vi-undo-push-insert! p 1 undo)
    (vi+ p 1)))

(def %vi-insert-escape
  (fn (_ p)
    (obj-set! %vi-ed ed-mode 0)
    (%vi-undo-queue-commit!)
    (obj-set! %vi-ed ed-count 0)
    (%vi-end-cmd-q!)
    (%vi-stat stale!)
    (if (if (vi< 0 (obj-ref %vi-ed ed-dot)) (if (= (byte-at %vi-text (vi- p 1)) #\newline) #f #t) #f)
      (vi- p 1)
      p)))

; Backspace: in replace mode, back over what was replaced, undoing it; else
; the byte before P out, onto the queue.  What replace mode's Backspace undoes
; is typing, and no redo's.
(def %vi-insert-backspace
  (fn (_ p)
    (match
      ((= (obj-ref %vi-ed ed-mode) 2)
        (if (vi< (obj-ref %vi-ed ed-replace-at) p)
          (do (%vi-undo-pop!) (%vi-txt forget-undone!) (vi- p 1))
          p))
      ((vi< 0 p) (%vi-hole-delete! (vi- p 1) (vi- p 1) %vi-allow-undo-queued))
      (#t p))))

; ^D: the indent of P's line back to the tab stop before it
(def %vi-insert-dedent
  (fn (_ p)
    (def bol (%vi-begin-line p))
    (def r (vi+ bol (%vi-indent-len bol)))
    (%vi-dedent-to p bol r (%vi-prev-tabstop (%vi-get-column r)))))

(def %vi-dedent-to
  (fn (self p bol r prev)
    (if (if (vi< bol r) (vi< prev (%vi-get-column r)) #f)
      (self (if (vi< bol p) (vi- p 1) p) bol
        (%vi-hole-delete! (vi- r 1) (vi- r 1) %vi-allow-undo-queued) prev)
      p)))

(def %vi-prev-tabstop
  (fn (_ col)
    (def ts (%vi-opts tabstop))
    (def m (vi% col ts))
    (vi- col (if (= m 0) ts m))))

(def %vi-indent-len
  (fn (_ p) (%vi-indent-end p p)))
(def %vi-indent-end
  (fn (self from p)
    (if (if (vi< p (vi- %vi-end 1)) (%vi-blank? (byte-at %vi-text p)) #f)
      (self from (vi+ p 1))
      (vi- p from))))

; the run's registers, editor/vi/registers; made as the run starts
(def %vi-regs Registers)

; the run's marks, editor/vi/marks; made anew as each file is read
(def %vi-marks Marks)

; the run's last search, editor/vi/search; made as the run starts
(def %vi-search Search)

; the run's files and their names, editor/vi/files; made as the run starts
(def %vi-files Files)

; busybox's text_yank: P through Q copied into register DEST, as a C string
(def %vi-text-yank!
  (fn (_ p q dest type)
    (def a (vi-min p q))
    (%vi-regs put! dest (vi-bsub %vi-text a (vi+ (vi- (vi-max p q) a) 1)) type)
    a))

; busybox's yank_status: what a command did to a register, in lines and bytes
(def %vi-yank-status!
  (fn (_ op s cnt)
    (%vi-status-line!
      (%str-concat
        (list op " " (%vi-num->str (%vi* (%vi-newlines-of s) cnt)) " lines ("
              (%vi-num->str (%vi* (byte-len s) cnt)) " chars) from ["
              (bytes->str (list (%vi-regs letter))) "]")))))

(def %vi-newlines-of
  (fn (self s)
    (%vi-count-in s 0 0)))
(def %vi-count-in
  (fn (self s i n)
    (if (vi< i (byte-len s))
      (self s (vi+ i 1) (if (= (byte-at s i) #\newline) (vi+ n 1) n))
      n)))

; busybox's yank_delete: START through STOP into the register as TYPE, then
; out of the text when DEL?; a partial range never starts on a newline
(def %vi-yank-delete
  (fn (_ start stop type del? undo)
    (def a (vi-min start stop))
    (def b (vi-max start stop))
    (if (if (= type 0) (= (byte-at %vi-text a) #\newline) #f) a
      (do (%vi-text-yank! a b (%vi-regs current) type)
          (if del? (%vi-hole-delete! a b undo) a)))))

; --- the commands -----------------------------------------------------------

; busybox's do_cmd: one key, in whichever mode the editor is in
;
; Where the command started is kept for dc1, which remembers a jump; '' moves
; it.  An operator's motion runs as a command of its own inside this one, so
; the outer command's start is put back when the inner is done.
(def %vi-do-cmd
  (fn (_ c)
    (def outer (obj-ref %vi-ed ed-began))
    (obj-set! %vi-ed ed-began (obj-ref %vi-ed ed-dot))
    (obj-set! %vi-ed ed-keep-aim #f)
    (obj-set! %vi-ed ed-error #f)
    (%vi-show-status-line!)
    (match
      ((%vi-cursor-key? c) (%vi-key-cmd c))
      ((= (obj-ref %vi-ed ed-mode) 2) (%vi-replace-key c))
      ((= (obj-ref %vi-ed ed-mode) 1) (%vi-insert-key c))
      (#t (%vi-key-cmd c)))
    (%vi-dc1 c)
    (obj-set! %vi-ed ed-began outer)))

; the keys that move the cursor in every mode: the arrows, Home, End, the
; pages and Delete -- codes -2 to -11, less Insert's -8
(def %vi-cursor-key?
  (fn (_ c) (if (vi< c -1) (if (vi< -12 c) (if (= c -8) #f #t) #f) #f)))

(def %vi-insert-key
  (fn (_ c)
    (match
      ((= c %vi-key-insert) (%vi-start-replace!))
      ((vi< 0 c) (obj-set! %vi-ed ed-dot (%vi-char-insert (obj-ref %vi-ed ed-dot) c %vi-allow-undo-queued)))
      (#t ()))))

; replace mode: past the end of the line it inserts; a byte replaced is taken
; out and the new one chained to it, so u puts the old one back
(def %vi-replace-key
  (fn (_ c)
    (match
      ((= c %vi-key-insert) (%vi-start-insert!))
      ((= (byte-at %vi-text (obj-ref %vi-ed ed-dot)) #\newline)
        (do (obj-set! %vi-ed ed-mode 1) (%vi-undo-queue-commit!) (%vi-insert-key c)))
      ((vi< 0 c) (%vi-replace-char c))
      (#t ()))))

(def %vi-replace-char
  (fn (_ c)
    (if (%vi-one-of? c (list #\escape #\backspace #\delete)) ()
      (obj-set! %vi-ed ed-dot (%vi-yank-delete (obj-ref %vi-ed ed-dot) (obj-ref %vi-ed ed-dot) 0 #t %vi-allow-undo)))
    (obj-set! %vi-ed ed-dot (%vi-char-insert (obj-ref %vi-ed ed-dot) c %vi-allow-undo-chain))))

; what every command ends with: an empty text gets its line back, the dot is
; kept in the text, a jump is remembered, and in command mode the dot is kept
; off a newline
(def %vi-dc1
  (fn (_ c)
    (if (= %vi-end 0)
      (do (%vi-char-insert 0 10 %vi-no-undo) (obj-set! %vi-ed ed-dot 0))
      ())
    (if (= (obj-ref %vi-ed ed-dot) %vi-end) () (obj-set! %vi-ed ed-dot (%vi-bound-dot (obj-ref %vi-ed ed-dot))))
    (if (= (obj-ref %vi-ed ed-dot) (obj-ref %vi-ed ed-began)) () (%vi-check-context c))
    (if (%vi-digit? c) () (obj-set! %vi-ed ed-count 0))
    (if (if (= (byte-at %vi-text (obj-ref %vi-ed ed-dot)) #\newline)
          (if (vi< 0 (vi- (obj-ref %vi-ed ed-dot) (%vi-begin-line (obj-ref %vi-ed ed-dot)))) (= (obj-ref %vi-ed ed-mode) 0) #f)
          #f)
      (obj-set! %vi-ed ed-dot (vi- (obj-ref %vi-ed ed-dot) 1))
      ())))

(def %vi-digit? (fn (_ c) (if (vi< c #\0) #f (if (vi< #\9 c) #f #t))))

; whether the key C is one of CS
(def %vi-one-of?
  (fn (self c cs)
    (match
      ((null? cs) #f)
      ((= c (first cs)) #t)
      (#t (self c (rest cs))))))

; a command COUNT times: the count typed before it, at least once
(def %vi-repeat
  (fn (self thunk)
    (thunk)
    (obj-set! %vi-ed ed-count (vi- (obj-ref %vi-ed ed-count) 1))
    (if (vi< 0 (obj-ref %vi-ed ed-count)) (self thunk) ())))

; busybox's dc_i and dc5: a change of mode ends a run of typing
(def %vi-start-insert!
  (fn (_) (%vi-opts newindent! -1) (obj-set! %vi-ed ed-mode 1) (%vi-undo-queue-commit!)))

(def %vi-start-replace!
  (fn (_) (obj-set! %vi-ed ed-mode 2) (%vi-undo-queue-commit!) (obj-set! %vi-ed ed-replace-at (obj-ref %vi-ed ed-dot))))

; a key in command mode: what the run's key table has for it
(def %vi-key-cmd
  (fn (_ c)
    (def run (keytable-at %vi-kt c kt-command))
    (if (null? run)
      (do (%vi-not-implemented (bytes->str (list (vi& c 255))))
          (%vi-end-cmd-q!))
      (run c))))

; j, Return, + and the arrow: down a line, to the column aimed at, or past
; the blanks for Return and +
(def %vi-cmd-down
  (fn (_ c)
    (def q (%vi-lines-down (obj-ref %vi-ed ed-dot)))
    (if (null? q) (%vi-indicate-error)
      (do (obj-set! %vi-ed ed-dot q)
          (if (if (= c #\return) #t (= c #\+))
            (%vi-dot-skip-over-ws!)
            (%vi-to-cindex!))))))

(def %vi-lines-down
  (fn (self q)
    (def p (%vi-next-line q))
    (match
      ((= p (%vi-end-line q)) ())
      ((vi< 1 (obj-ref %vi-ed ed-count)) (do (obj-set! %vi-ed ed-count (vi- (obj-ref %vi-ed ed-count) 1)) (self p)))
      (#t p))))

(def %vi-cmd-up
  (fn (_ c)
    (def q (%vi-lines-up (obj-ref %vi-ed ed-dot)))
    (if (null? q) (%vi-indicate-error)
      (do (obj-set! %vi-ed ed-dot q)
          (if (= c #\-) (%vi-dot-skip-over-ws!) (%vi-to-cindex!))))))

(def %vi-lines-up
  (fn (self q)
    (def p (%vi-prev-line q))
    (match
      ((= p (%vi-begin-line q)) ())
      ((vi< 1 (obj-ref %vi-ed ed-count)) (do (obj-set! %vi-ed ed-count (vi- (obj-ref %vi-ed ed-count) 1)) (self p)))
      (#t p))))

(def %vi-to-cindex!
  (fn (_)
    (obj-set! %vi-ed ed-dot
      (if (= (obj-ref %vi-ed ed-aim) -1) (%vi-end-line (obj-ref %vi-ed ed-dot)) (%vi-move-to-col (obj-ref %vi-ed ed-dot) (obj-ref %vi-ed ed-aim))))
    (obj-set! %vi-ed ed-keep-aim #t)))

(def %vi-cmd-digit
  (fn (_ c)
    (if (if (= c #\0) (vi< (obj-ref %vi-ed ed-count) 1) #f)
      (%vi-dot-begin!)
      (obj-set! %vi-ed ed-count (vi+ (%vi* (obj-ref %vi-ed ed-count) 10) (vi- c #\0))))))

(def %vi-cmd-dollar
  (fn (self)
    (%vi-dot-end!)
    (obj-set! %vi-ed ed-count (vi- (obj-ref %vi-ed ed-count) 1))
    (if (vi< 0 (obj-ref %vi-ed ed-count)) (do (%vi-dot-next!) (self)) ())
    (obj-set! %vi-ed ed-aim -1)
    (obj-set! %vi-ed ed-keep-aim #t)))

(def %vi-cmd-append
  (fn (_)
    (if (= (byte-at %vi-text (obj-ref %vi-ed ed-dot)) #\newline) () (obj-set! %vi-ed ed-dot (vi+ (obj-ref %vi-ed ed-dot) 1)))
    (%vi-start-insert!)))

(def %vi-cmd-open-below
  (fn (_)
    (%vi-dot-end!)
    (%vi-cmd-open)
    (%vi-start-insert!)))

; O opens with the indent of the line it opens above, when autoindent puts
; one in; char_insert leaves the cursor on the new line then
(def %vi-cmd-open-above
  (fn (_)
    (%vi-dot-begin!)
    (%vi-opts newindent! (%vi-get-column (vi+ (obj-ref %vi-ed ed-dot) (%vi-indent-len (obj-ref %vi-ed ed-dot)))))
    (%vi-cmd-open)
    (if (%vi-opt? %vi-ai) () (%vi-dot-prev!))
    (%vi-start-insert!)))

(def %vi-cmd-open
  (fn (_)
    (obj-set! %vi-ed ed-mode 1)
    (obj-set! %vi-ed ed-dot (%vi-char-insert (obj-ref %vi-ed ed-dot) 10 %vi-allow-undo))))

; x, X and s: the byte under the cursor, or before it, COUNT times, never a
; newline, each chained to the one before; s goes on into insert mode
(def %vi-cmd-x
  (fn (_ c)
    (def undo (list %vi-allow-undo))
    (%vi-repeat
      (fn (_)
        (def at (if (= c #\X) (vi- (obj-ref %vi-ed ed-dot) 1) (obj-ref %vi-ed ed-dot)))
        (if (if (vi< at 0) #t (= (byte-at %vi-text at) #\newline)) ()
          (do (obj-set! %vi-ed ed-dot at)
              (obj-set! %vi-ed ed-dot (%vi-yank-delete (obj-ref %vi-ed ed-dot) (obj-ref %vi-ed ed-dot) 0 #t (first undo)))
              (set-first! undo %vi-allow-undo-chain)))))
    (%vi-end-cmd-q!)
    (if (= c #\s) (%vi-start-insert!) ())))

(def %vi-cmd-delete-key
  (fn (_)
    (if (vi< (obj-ref %vi-ed ed-dot) (vi- %vi-end 1))
      (obj-set! %vi-ed ed-dot (%vi-yank-delete (obj-ref %vi-ed ed-dot) (obj-ref %vi-ed ed-dot) 0 #t %vi-allow-undo))
      ())))

; busybox's get_motion_char: the key after an operator, a count typed before
; it multiplying the operator's
(def %vi-get-motion-char
  (fn (_)
    (def c (%vi-get-one-char))
    (if (if (%vi-digit? c) (if (= c #\0) #f #t) #f)
      (%vi-motion-count c 0)
      (do (if (= c #\0) (obj-set! %vi-ed ed-count 0) ()) c))))

(def %vi-motion-count
  (fn (self c cnt)
    (if (%vi-digit? c)
      (self (%vi-get-one-char) (vi+ (%vi* cnt 10) (vi- c #\0)))
      (do (obj-set! %vi-ed ed-count (%vi* (if (= (obj-ref %vi-ed ed-count) 0) 1 (obj-ref %vi-ed ed-count)) cnt)) c))))

(def %vi-cmd-escape
  (fn (_)
    (if (= (obj-ref %vi-ed ed-mode) 0) (%vi-indicate-error) ())
    (obj-set! %vi-ed ed-mode 0)
    (%vi-undo-queue-commit!)
    (%vi-end-cmd-q!)
    (%vi-stat stale!)))

; ZZ writes a changed file and ends, unless files are left to edit; ZQ ends
(def %vi-cmd-z
  (fn (_)
    (def c (%vi-get-one-char))
    (match
      ((= c #\Q) (do (%vi-abandon!) (%vi-files last!)))
      ((if (= c #\Z) #f #t) (%vi-indicate-error))
      ((= (%vi-modified) 0) (%vi-zz-ends))
      ((if (%vi-files read-only?) (if (null? (%vi-files name)) #f #t) #f)
        (%vi-status-line-bold! (string-append "'" (%vi-files name) "' is read only")))
      (#t (%vi-zz-written (%vi-save (%vi-files name) 0 %vi-end))))))

(def %vi-zz-written
  (fn (_ cnt)
    (match
      ((Err err? cnt) (%vi-status-line-bold! (string-append "Write error: " (file-err-text cnt))))
      ((= cnt %vi-end) (%vi-zz-ends))
      (#t ()))))

(def %vi-zz-ends
  (fn (_)
    (def more (%vi-files left))
    (if (vi< 0 more)
      (do (%vi-modified! 0)
          (%vi-status-line-bold! (string-append (%vi-num->str more) " more file(s) to edit")))
      (obj-set! %vi-ed ed-open 0))))

; --- files ------------------------------------------------------------------

; busybox's file_write: the text [FROM, TO) into NAME, opened without O_TRUNC
; and cut to what was written; answers the bytes written, -2 with no name, or
; the io Err the open failed with
(def %vi-file-write
  (fn (_ name from to)
    (if (null? name) -2
      (%vi-write-fd (file-open-or-err (fn (_ p) (File open p (list (lit wronly) (lit creat)) 438)) name)
        from to))))

; the text [FROM, TO) written with no name given: into the file edited, NAME,
; or kept in the field, once it is in; answers as %vi-file-write does
(def %vi-save
  (fn (_ name from to)
    (if (if (not (%vi-field?)) #t (null? name)) (%vi-file-write name from to)
      (do (%vi-field keep! (vi-bsub %vi-text from (vi- to from)))
          (vi- to from)))))

; the editing ended whatever was changed, by :q! or ZQ
(def %vi-abandon!
  (fn (_)
    (if (not (%vi-field?)) () (%vi-field drop!))
    (obj-set! %vi-ed ed-open 0)))

(def %vi-write-fd
  (fn (_ fd from to)
    (if (Err err? fd) fd
      (%vi-write-close fd (%vi-write-all fd from (vi- to from) 0)))))

(def %vi-write-close
  (fn (_ fd n)
    (file-truncate fd n)
    (file-close fd)
    n))

(def %vi-write-all
  (fn (_ fd at left done) (vi+ done (%vi-txt write-to fd at (vi+ at left)))))

; busybox's file_insert: NAME's bytes put in at P; answers the count read, or
; -1 when it could not be opened.  The first file read is read-only when it
; cannot be written.
(def %vi-file-insert
  (fn (_ name p initial?)
    (def fd (file-open-or-err file-open-read name))
    (if (Err err? fd)
      (do (if initial? () (%vi-status-line-bold! (string-append "'" name "' " (file-err-text fd))))
          -1)
      (%vi-file-insert-fd name fd p initial?))))

(def %vi-file-insert-fd
  (fn (_ name fd p initial?)
    (def st (file-stat-full name))
    (def cnt
      (if (if (null? st) #f (eq? (Assoc get (lit file-type) st) (lit file)))
        (%vi-read-in fd p (Assoc get (lit size) st) name)
        (do (%vi-status-line-bold! (string-append "'" name "' is not a regular file")) -1)))
    (file-close fd)
    (if (if initial? (%vi-unwritable? name st) #f) (%vi-files read-only! 1) ())
    cnt))

(def %vi-unwritable?
  (fn (_ name st)
    (if (vi< (cu-ptr-call %vi-c-access name 2) 0) #t
      (if (null? st) #f (= (vi& (Assoc get (lit mode) st) 146) 0)))))

(def %vi-read-in
  (fn (_ fd p size name)
    (def cnt (%vi-txt read! fd p size))
    (%vi-sync!)
    (if (vi< cnt size)
      (%vi-status-line-bold! (string-append "can't read '" name "'"))
      (%vi-undo-push-insert! p size %vi-allow-undo))
    cnt))

; busybox's init_text_buffer: the text is NAME's, or one empty line
(def vi-init-text-buffer!
  (fn (_ name)
    (%vi-files rename! name)
    (%vi-text-fill! (fn (_) (if (null? name) -1 (%vi-file-insert name 0 #t))))))

; the text made what (PUT) puts at its start, ended by a newline, with nothing
; to undo and nothing changed; answers PUT's count of bytes
(def %vi-text-fill!
  (fn (_ put)
    (%vi-text-init!)
    (def rc (put))
    (if (if (vi< rc 1) #t (if (= (byte-at %vi-text (vi- %vi-end 1)) #\newline) #f #t))
      (%vi-char-insert %vi-end 10 %vi-no-undo)
      ())
    (%vi-undo-flush!)
    (%vi-modified! 0)
    (set! %vi-marks (Marks make))
    rc))

; the text made S
(def %vi-text-load!
  (fn (_ s)
    (%vi-text-fill!
      (fn (_)
        (if (= (byte-len s) 0) () (%vi-take! (%vi-txt insert! 0 s)))
        (byte-len s)))))

; --- the session ------------------------------------------------------------

; busybox's edit_file: the text read by (LOAD), then keys until a command ends
; the editing
(def %vi-edit-file
  (fn (_ load)
    (obj-set! %vi-ed ed-open 1)
    (%vi-term raw!)
    (obj-set! %vi-vw view-rows 24)
    (obj-set! %vi-vw view-columns 80)
    (set! %vi-rowcol-error (%vi-query-dims!))
    (if %vi-rowcol-error (%vi-ask-terminal!) ())
    (%vi-new-screen!)
    (load)
    (%vi-marks put! (Marks jump) 0)
    (%vi-marks put! (Marks before) 0)
    (obj-set! %vi-vw view-row 0)
    (obj-set! %vi-vw view-column 0)
    (%vi-reset!)
    (%vi-reps clear!)
    (%vi-initial-cmds-run!)
    (%vi-redraw! #f)
    (def end (%vi-keys ()))
    (%vi-bottom-clear)
    (%vi-flush!)
    (%vi-term cooked!)
    end))

(def %vi-reset!
  (fn (_)
    (obj-set! %vi-ed ed-mode 0)
    (obj-set! %vi-ed ed-count 0)
    (obj-set! %vi-vw view-left 0)))

; one key at a time while the editing lasts; answers nil, or the Err that
; ended the input
(def %vi-keys
  (fn (self ended)
    (if (if (vi< 0 (obj-ref %vi-ed ed-open)) (null? ended) #f)
      (self (%vi-one-key))
      ended)))

(def %vi-one-key
  (fn (_)
    (guard (e (%vi-caught e))
      (%vi-key-step))))

; a key done, then the screen drawn and the heap swept -- unless more keys are
; already waiting, as when text is pasted: then they come first
(def %vi-key-step
  (fn (_)
    (def c (%vi-get-one-char))
    (%vi-line-kept!)
    (%vi-dot-watch! c)
    (%vi-do-cmd c)
    (if (%vi-in idle?)
      (do (%vi-refresh! #f) (%vi-show-status-line!) (%vi-sweep-if-due!))
      ())
    ()))

; the heap swept once the objects live have grown %vi-heap-room past what the
; last sweep left: a sweep walks every live object, the whole editor included,
; so it costs the same whatever a key left, and is paid every few keys, not
; every key.  The live count is the engine's, read without a walk.
(def %vi-heap-room 262144)
(def %vi-heap-floor 0)
(def %vi-live-objects
  (fn (_) (%cell-int (first (%reflect-base-cell (lit alloc-count))))))
(def %vi-sweep-if-due!
  (fn (_)
    (if (vi< (vi+ %vi-heap-floor %vi-heap-room) (%vi-live-objects))
      (do (cu-heap-collect) (set! %vi-heap-floor (%vi-live-objects)))
      ())))

; ^C, the engine's STOP: back to the top of the file in command mode, as
; busybox's siglongjmp to its restart point; the end of the input ends the
; editing
(def %vi-caught
  (fn (_ e)
    (match
      ((Err stop? e) (%vi-restart!))
      ((eq? (cu-err-label e) (lit vi-eof)) e)
      (#t (error e)))))

; busybox's restart point in edit_file: the top of the file, command mode, no
; count and no left offset, nothing kept for .
(def %vi-restart!
  (fn (_)
    (obj-set! %vi-vw view-top 0)
    (obj-set! %vi-ed ed-dot 0)
    (%vi-reset!)
    (%vi-reps clear!)
    (%vi-redraw! #f)
    ()))

; busybox's INIT_G: every run starts from the same state, whatever the run
; before it left -- the column j aims for, the registers, the left offset
(def vi-init-g!
  (fn (_)
    (set! %vi-files (Files make))
    (%vi-pane-make!)
    (set! %vi-view (View make))
    (set! %vi-vw (%vi-view cells))
    (set! %vi-scr (Shown make))
    (set! %vi-sc (%vi-scr cells))
    (set! %vi-stat (Status make))
    (set! %vi-stat-cells (%vi-stat cells))
    (set! %vi-regs (Registers make))
    (set! %vi-edit (Editing make))
    (set! %vi-ed (%vi-edit cells))
    (set! %vi-search (Search make))
    (%vi-options-init!)
    (%vi-undo-init!)
    (%vi-dot-init!)))

; busybox's vi_main: each file in turn on the alternate screen
; busybox's vi_main from its getopt32: -H lists the features and -h the
; usage, both ending at once; -R reads every file read-only; each -c is run
; when the first file is in
; the run's tables made those of V, a Vi
(def %vi-tables!
  (fn (_ v)
    (set! %vi-kt ((v keys) cells))
    (set! %vi-commands (v commands))
    (set! %vi-option-table (v options))))

(def %vi-start
  (fn (_ argv v)
    (%vi-tables! v)
    (def o (%vi-parse argv))
    (match
      ((Opts on? o "-H") (do (%vi-show-help) (%vi-usage)))
      ((Opts on? o "-h") (%vi-usage))
      (#t (%vi-main (Opts operands o) (Opts values o "-c") (Opts on? o "-R"))))))

(def %vi-show-help
  (fn (_)
    (%vi-term write
      (%str-concat
        (list "These features are available:"
              "\n\tPattern searches with / and ?"
              "\n\tLast command repeat with ."
              "\n\tLine marking with 'x"
              "\n\tNamed buffers with \"x"
              "\n\tSome colon mode commands with :"
              "\n\tSettable options with \":set\""
              "\n\tSignal catching- ^C"
              "\n\tJob suspend and resume with ^Z"
              "\n\tAdapt to window re-sizes\n")))))

; each file in turn on the alternate screen, after $EXINIT's commands or,
; when it is not set, ~/.exrc's
(def %vi-main
  (fn (_ files cmds ro?)
    (%vi-resolve!)
    (vi-init-g!)
    (if ro? (%vi-files read-only! 2) ())
    (%vi-files args! files)
    (set! %vi-initial-cmds cmds)
    (%vi-startup-cmds!)
    (%vi-put (%vi-pane enter))
    (guard (e (do (%vi-term cooked!) (error e)))
      (%vi-each-file))))

(def %vi-each-file
  (fn (self)
    (def ended (%vi-edit-file (fn (_) (vi-init-text-buffer! (%vi-files current)))))
    (%vi-files next!)
    (match
      ((not (null? ended)) (%vi-input-ended))
      ((vi< (%vi-files at) (%vi-files count)) (self))
      (#t (do (%vi-put (%vi-pane leave)) (%vi-flush!) 0)))))

(def %vi-input-ended
  (fn (_)
    (file-write 2 "vi: can't read user input\n")
    1))

; --- a field ----------------------------------------------------------------

; TEXT edited in a rectangle of another program's screen, by what OPTS gives;
; answers as Field answer does.  The end of the input raises, with the text as
; it was then in its data, so the host can keep it.
(def %vi-field-run
  (fn (_ text opts)
    (if (not (%vi-field?)) ()
      (Err raise (lit state) "vi: a text is being edited already" ()))
    (def given (fn (_ key) (Assoc get key opts)))
    (List for-each
      (fn (_ key)
        (if (null? (given key)) (Err raise (lit value) (Str8 str "vi: edit needs " key) ()) ()))
      (list (lit rect) (lit read) (lit ready?) (lit write)))
    (def f (Field make text (given (lit rect))))
    (%vi-resolve!)
    (set! %vi-field f)
    (def ended
      (guard (e (do (set! %vi-field Field) (error e)))
        (%vi-field-edit f given)))
    (set! %vi-field Field)
    (if (null? ended) (f answer)
      (Err raise (lit io) "vi: the input ended"
        (list (pair (lit text) (vi-bsub %vi-text 0 %vi-end)))))))

(def %vi-field-edit
  (fn (_ f given)
    (def ready? (given (lit ready?)))
    (def env (if (null? (given (lit getenv))) sys-getenv (given (lit getenv))))
    (%vi-input! (%vi-field-reader (given (lit read))) (fn (_ ms) (%vi-flush!) (ready? ms)))
    (set! %vi-term
      (Terminal make
        (list 'write (given (lit write))
              'shell (fn (_ . cmd) 0)
              'getenv (fn (_ n) (if (if (string=? n "LINES") #t (string=? n "COLUMNS")) () (env n)))
              'measure (fn (_) (let ((r (f rect))) (pair (List ref 3 r) (List ref 2 r))))
              'raw (fn (_) ())
              'cooked (fn (_) ())
              'stop (fn (_) ()))))
    (%vi-tables! %vi-busybox)
    (vi-init-g!)
    (set! %vi-initial-cmds ())
    (%vi-startup-cmds!)
    (%vi-files rename! (if (null? (given (lit name))) "text" (given (lit name))))
    (f begin!)
    (%vi-edit-file (fn (_) (%vi-text-load! (f current))))))

; the host's READ as vi reads it: 'resize is answered here, and ^C, which a
; terminal in raw mode sends as a byte, is the interrupt it is to vi
(def %vi-field-reader
  (fn (_ read)
    (fn (self)
      (def b (read))
      (match
        ((null? b) ())
        ((eq? b (lit resize)) (do (%vi-field-moved!) (self)))
        ((= b 3) (error "STOP"))
        (#t b)))))

; the rectangle asked for again, and all of the screen drawn in it
(def %vi-field-moved!
  (fn (_)
    (%vi-field moved!)
    (%vi-pane-make!)
    (%vi-winched!)))

; the applet: keys from the terminal on stdin, the screen to stdout, the keys,
; the colon commands and the options being those of V, a Vi
(def cu-vi
  (fn (_ argv v)
    (cu-stdin-to-command!)
    (%vi-input! %vi-tty-read %vi-tty-ready?)
    (def saved (list ()))
    (set! %vi-term
      (Terminal make
        (list 'write %vi-tty-write
              'shell %vi-tty-shell
              'getenv sys-getenv
              'measure (fn (_) (Term measure 0))
              'raw (fn (_) (set-first! saved (Term raw-with-signals! 0)))
              'cooked (fn (_) (Term restore! 0 (first saved)))
              'stop (fn (_) (sys-kill (Sys getpid) (Sys sigstop))))))
    (Sys catch-signal (Sys sigwinch))
    (Sys catch-signal (Sys sigtstp))
    (def st (guard (e (do (%vi-signals-default!) (error e))) (%vi-start argv v)))
    (%vi-signals-default!)
    st))

(def %vi-tty-arrived?
  (fn (_ sig)
    (Sys take-signal (if (eq? sig (lit winch)) (Sys sigwinch) (Sys sigtstp)))))

(def %vi-signals-default!
  (fn (_)
    (Sys signal (Sys sigwinch) (Sys sig-dfl))
    (Sys signal (Sys sigtstp) (Sys sig-dfl))))

; busybox's readit: wait until a byte can be read, then read it; a signal
; that comes first is handled, then the wait goes on.  stdin may come
; non-blocking, so a read that would block, or was interrupted, is tried
; again; any other failure, like the end, ends the input.
(def %vi-byte-buf (str-make-raw 1))
(def %vi-tty-read
  (fn (self)
    (%vi-signals! %vi-tty-arrived?)
    (def p (%vi-poll 0 1 -1))
    (if (if (vi< p 0) (%vi-again? p) #f) (self) (%vi-tty-read-byte self))))
(def %vi-tty-read-byte
  (fn (_ again)
    (def r (File read 0 %vi-byte-buf 1))
    (match
      ((vi< 0 r) (vi& (byte-at %vi-byte-buf 0) 255))
      ((= r 0) ())
      ((%vi-again? r) (again))
      (#t ()))))

(def %vi-again?
  (fn (_ r)
    (def sym (file-err-sym (Err from-errno (Err errno-of r) (lit read) "stdin")))
    (if (eq? sym (lit eagain)) #t (eq? sym (lit eintr)))))

(def %vi-tty-ready?
  (fn (_ ms)
    (%vi-flush!)
    (vi< 0 (%vi-poll 0 1 ms))))

; poll(2) on FD for EVENTS (1 in, 4 out), MS milliseconds, -1 for ever: struct
; pollfd is an int fd and two shorts, the events first
(def %vi-pollfd (str-make-raw 8))
(def %vi-poll
  (fn (_ fd events ms)
    (def p (vi-str->ptr %vi-pollfd))
    (vi-ptr-set! p 0 fd 4)
    (vi-ptr-set! p 4 events 2)
    (vi-ptr-set! p 6 0 2)
    (cu-ptr-call %vi-c-poll p 1 ms)))

; the screen's bytes all written to stdout, waiting while it is full
(def %vi-tty-write
  (fn (self s)
    (def n (byte-len s))
    (def r (File write 1 s n))
    (match
      ((= r n) ())
      ((vi< 0 r) (self (vi-bsub s r (vi- n r))))
      ((%vi-again? r) (do (%vi-poll 1 4 -1) (self s)))
      (#t ()))))

; --- for the specs ----------------------------------------------------------

; a run with typed keys: BURSTS as editor/vi/typed takes them; ROWS by COLS the
; window, which says nothing of its size when they are 0.  %vi-typed-waiting is
; a burst already there when vi starts.  Answers the exit status; what was drawn
; is in %vi-drawn, and the script, with how many times vi stopped itself, in
; %vi-script.
(def %vi-drawn ())
(def %vi-typed-waiting "")
(def %vi-script Typed)

(def vi-typed
  (fn (_ argv bursts rows cols . v)
    (def t
      (Typed make %vi-typed-waiting bursts (if (= rows 0) () (pair cols rows))
        %vi-signals!))
    (set! %vi-script t)
    (set! %vi-typed-waiting "")
    (set! %vi-drawn ())
    (%vi-input! (fn (_) (t read)) (fn (_ . ms) (t ready?)))
    (set! %vi-term
      (Terminal make
        (list 'write (fn (_ s) (set! %vi-drawn (pair s %vi-drawn)))
              'shell %vi-typed-shell
              'getenv (fn (_ n) (%vi-env-ref n %vi-typed-env))
              'measure (fn (_) (t dims))
              'raw (fn (_) ())
              'cooked (fn (_) ())
              'stop (fn (_) (t stop!)))))
    (%vi-start argv (if (null? v) %vi-busybox (first v)))))

; The module's other files, read into it here, in the order they load.
(include-once "./move.x")
(include-once "./edit.x")
(include-once "./ex.x")
(include-once "./set.x")
(include-once "./undo.x")
(include-once "./syntax.x")
(include-once "./bindings.x")

(def-class Vi ()
  (doc "busybox's vi (editors/vi.c): its screen, its keys, its messages. A Vi is one an editor built on it may add keys, colon commands and options to."
    (example "(let ((v (Vi make))) ((v keys) jumps! (list 42)) (list ((v keys) jumps? 42) (((Vi make) keys) jumps? 42)))" "(#t #f)")
    (see main) (see edit) (see make) (see keys) (see commands) (see options) (see message!)
    (see change!) (see cursor) (see cursor!))

  keys      ; what each key does, a Keytable of its own
  commands  ; what each colon command does, an Extable of its own
  options   ; what :set knows of each option, an Optiontable of its own

  (static
    (method main (self (param argv LIST "The command line after the program's name, as strings"))
      (doc "vi on the terminal: the keys from standard input, the screen to standard output, each FILE of ARGV edited in turn, with -c CMD, -R and -H as busybox takes them."
        (returns INTEGER "The exit status")
        (sample "(Vi main (list \"notes.txt\"))" "0"))
      (cu-vi argv %vi-busybox))

    (method edit (self (param text STRING "The text to edit")
                       (param opts ALIST "(rect . FN) answers (ROW COL ROWS COLS), from 0; (read . FN) the next byte, blocking, 'resize or nil; (ready? . FN) whether a byte comes within MS milliseconds; (write . FN) takes escapes; (name . STRING) names the text; (getenv . FN) reads the environment"))
      (doc "vi on TEXT in a rectangle of a screen the caller has raw. ZZ, :wq and :x answer the text; :w keeps it and goes on; :q, refused after a change, answers it as kept last or as it was; :q! and ZQ answer what :w kept last, or nil. The text answered ends in a newline."
        (returns ANY "The text, or nil when it was dropped")
        (note "rect is asked at the start, and again when read answers 'resize; vi then draws all of itself. Under 2 rows or 2 columns raises 'value at the start.")
        (note "The end of the input raises 'io, its data ((text . STRING)), the text as it was then. One text at a time: a second edit raises 'state.")
        (note "$EXINIT or ~/.exrc applies. :! and :features are refused, since they write over the caller's screen. Showing the cursor is the caller's.")
        (sample "(Vi edit \"Hello\\n\" (list (pair 'rect (fn (_) (list 4 0 12 80))) (pair 'read read) (pair 'ready? ready?) (pair 'write write)))" "\"Hello\\n\""))
      (%vi-field-run text opts))

    (method message! (self (param text STRING "What to say"))
      (doc "TEXT on the bottom line of the vi that is running, until the next message: what a key or a colon command added to a vi answers with."
        (returns ANY "Nothing of use")
        (sample "(((Vi make) commands) command! \"version\" 1 (fn (_ x) (Vi message! \"1.0\")))" ""))
      (%vi-status-line! text))

    (method change! (self (param run CALLABLE "A function of the running vi's Text"))
      (doc "RUN called with the text of the vi that is running, an editor/vi/text Text, and vi told of what it did: how a key or a colon command added to a vi changes the text. A change that u is to take back is pushed on the Text before it is made."
        (returns ANY "What RUN answered")
        (sample "(Vi change! (fn (_ t) (t inserted! (Vi cursor) \"hello\" (Undo alone))))" ""))
      (%vi-undo-queue-commit!)
      (def answered (run %vi-txt))
      (%vi-sync!)
      answered)

    (method cursor (self)
      (doc "Where the cursor of the vi that is running is, as an offset in its text."
        (returns INTEGER "The offset")
        (sample "(Vi cursor)" "0"))
      (obj-ref %vi-ed ed-dot))

    (method cursor! (self (param p INTEGER "An offset"))
      (doc "The cursor of the vi that is running put at P, or at the nearest place the text has."
        (returns INTEGER "Where it is")
        (sample "(Vi cursor! 0)" "0"))
      (obj-set! %vi-ed ed-dot (%vi-bound-dot p))
      (obj-ref %vi-ed ed-dot))

    (method make (self)
      (doc "A vi whose keys, colon commands and options do as busybox's, until they are changed; changing them changes no other."
        (returns Vi "New vi"))
      (new-from self
        (list 'keys (%vi-busybox-keys copy) 'commands (%vi-busybox-commands copy)
              'options (%vi-busybox-options copy)))))

  (method keys (self)
    (doc "What each key does in this vi's command mode, to add to or change before it runs."
      (returns Keytable "The keys")
      (example "(null? (((Vi make) keys) command 113))" "#t"))
    (field 'keys))

  (method commands (self)
    (doc "What each colon command does in this vi, to add to before it runs. One added is asked before those here, so it can take a word busybox gives another."
      (returns Extable "The commands")
      (example "(null? (((Vi make) commands) find \"split\"))" "#f")
      (example "(null? (((Vi make) commands) find \"bnext\"))" "#t"))
    (field 'commands))

  (method options (self)
    (doc "The options :set knows in this vi, to add to before it runs."
      (returns Optiontable "The options")
      (example "(((Vi make) options) shown (Options make))" "\"noautoindent noexpandtab noflash noignorecase noshowmatch tabstop=8\""))
    (field 'options))

  (method run (self (param argv LIST "The command line after the program's name, as strings"))
    (doc "This vi on the terminal, as Vi main."
      (returns INTEGER "The exit status")
      (sample "((Vi make) run (list \"notes.txt\"))" "0"))
    (cu-vi argv self)))

; busybox's vi, which Vi main and Vi edit run; nothing adds to it
(def %vi-busybox (Vi make))

(provide editor/vi/editor Vi vi% vi& vi+ vi- vi-bsub vi-bundle-version vi-dim vi-in?
  vi-init-g! vi-init-text-buffer! vi-key-down vi-key-end vi-key-home
  vi-key-page-down vi-key-page-up vi-key-up vi-max vi-min vi-num-from
  vi-ptr-set! vi-sequences vi-str->ptr vi-typed vi-version-at vi/ vi<)
