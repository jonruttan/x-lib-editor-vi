; # x-lib-editor-vi -- the vi editor, as a library
;
; ## lib/editor/vi/bindings.x -- busybox's keys
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's do_cmd switch, the motions its find_range takes, its
; modifying_cmds and the commands its check_context remembers a jump for, as
; one Keytable.  It is read, never changed: an editor adding keys takes a copy.

(module editor/vi/editor)

(def %vi-busybox-keys (Keytable make))

; KEYS run RUN, and after an operator make the range RANGE, nil for none
(def %vi-bind!
  (fn (_ keys run range)
    (%vi-busybox-keys command! keys run)
    (if (null? range) () (%vi-busybox-keys motion! keys range))))

; --- moving -----------------------------------------------------------------

(def %vi-key-left! (fn (_) (%vi-repeat %vi-dot-left!)))
(def %vi-key-right! (fn (_) (%vi-repeat %vi-dot-right!)))

(%vi-bind! (list #\h #\backspace #\delete) %vi-key-left! %vi-range-before)
(%vi-bind! (list %vi-key-left) %vi-key-left! ())
(%vi-bind! (list #\l #\space) %vi-key-right! %vi-range-right)
(%vi-bind! (list %vi-key-right) %vi-key-right! ())
(%vi-bind! (list #\j #\newline #\return #\+) %vi-cmd-down %vi-range-whole)
(%vi-bind! (list vi-key-down) %vi-cmd-down ())
(%vi-bind! (list #\k #\-) %vi-cmd-up %vi-range-whole)
(%vi-bind! (list vi-key-up) %vi-cmd-up ())
(%vi-bind! (list #\0) %vi-cmd-digit %vi-range-before)
(%vi-bind! (List range #\1 (vi+ #\9 1)) %vi-cmd-digit ())
(%vi-bind! (list #\$) %vi-cmd-dollar %vi-range-through)
(%vi-bind! (list vi-key-end) %vi-cmd-dollar ())
(%vi-bind! (list vi-key-home) %vi-dot-begin! ())
(%vi-bind! (list #\^) %vi-cmd-caret %vi-range-before)
(%vi-bind! (list #\|) %vi-cmd-bar %vi-range-before)
(%vi-bind! (list #\w) %vi-cmd-w %vi-range-words)
(%vi-bind! (list #\W) %vi-cmd-wbe-blank %vi-range-words)
(%vi-bind! (list #\b) %vi-cmd-be %vi-range-before)
(%vi-bind! (list #\e) %vi-cmd-be %vi-range-through)
(%vi-bind! (list #\B) %vi-cmd-wbe-blank %vi-range-before)
(%vi-bind! (list #\E) %vi-cmd-wbe-blank %vi-range-through)
(%vi-bind! (list #\f #\t) %vi-cmd-find %vi-range-through)
(%vi-bind! (list #\F #\T) %vi-cmd-find %vi-range-before)
(%vi-bind! (list #\; #\,) %vi-cmd-refind ())
(%vi-bind! (list #\G) %vi-cmd-G %vi-range-whole)
(%vi-bind! (list #\g) %vi-cmd-g %vi-range-whole)
(%vi-bind! (list #\H #\L) %vi-cmd-HL %vi-range-whole)
(%vi-bind! (list #\M) %vi-cmd-M ())
(%vi-bind! (list #\%) %vi-cmd-percent %vi-range-through)
(%vi-bind! (list #\{ #\}) %vi-cmd-paragraph %vi-range-paragraph)
(%vi-bind! (list #\') %vi-cmd-goto-mark %vi-range-whole)
(%vi-bind! (list #\m) %vi-cmd-mark ())
(%vi-bind! (list #\/ #\?) %vi-cmd-search %vi-range-found)
(%vi-bind! (list #\n) (fn (_) (%vi-search-again 1)) %vi-range-found)
(%vi-bind! (list #\N) (fn (_) (%vi-search-again -1)) %vi-range-found)

; --- the screen -------------------------------------------------------------

(%vi-bind! (list (%vi-ctrl #\B) (%vi-ctrl #\F) (%vi-ctrl #\U) (%vi-ctrl #\D)
                 (%vi-ctrl #\Y) (%vi-ctrl #\E) vi-key-page-up vi-key-page-down)
  %vi-cmd-scroll ())
(%vi-bind! (list #\z) %vi-cmd-z-scroll ())
(%vi-bind! (list (%vi-ctrl #\L) (%vi-ctrl #\R)) (fn (_) (%vi-redraw! #t)) ())
(%vi-bind! (list (%vi-ctrl #\G)) (fn (_) (%vi-stat stale!)) ())

; --- the text ---------------------------------------------------------------

(%vi-bind! (list #\i %vi-key-insert) %vi-start-insert! ())
(%vi-bind! (list #\a) %vi-cmd-append ())
(%vi-bind! (list #\A) (fn (_) (%vi-dot-end!) (%vi-cmd-append)) ())
(%vi-bind! (list #\I) (fn (_) (%vi-cmd-caret) (%vi-start-insert!)) ())
(%vi-bind! (list #\o) %vi-cmd-open-below ())
(%vi-bind! (list #\O) %vi-cmd-open-above ())
(%vi-bind! (list #\R) %vi-start-replace! ())
(%vi-bind! (list #\r) %vi-cmd-r ())
(%vi-bind! (list #\x #\X #\s) %vi-cmd-x ())
(%vi-bind! (list %vi-key-delete) %vi-cmd-delete-key ())
(%vi-bind! (list #\c #\d #\y) %vi-cmd-cdy %vi-range-doubled)
(%vi-bind! (list #\Y) %vi-cmd-cdy ())
(%vi-bind! (list #\< #\>) %vi-cmd-shift %vi-range-doubled)
(%vi-bind! (list #\D #\C) %vi-cmd-DC ())
(%vi-bind! (list #\p #\P) %vi-cmd-put ())
(%vi-bind! (list #\") %vi-cmd-name-reg ())
(%vi-bind! (list #\J) %vi-cmd-J ())
(%vi-bind! (list #\~) %vi-cmd-tilde ())
(%vi-bind! (list #\u) %vi-undo-pop! ())
(%vi-bind! (list #\U) %vi-cmd-U ())
(%vi-bind! (list #\.) %vi-cmd-dot ())

; --- the rest ---------------------------------------------------------------

(%vi-bind! (list #\null) (fn (_) ()) ())
(%vi-bind! (list #\escape) %vi-cmd-escape ())
(%vi-bind! (list #\:) (fn (_) (%vi-colon (%vi-get-input-line ":"))) ())
(%vi-bind! (list #\Z) %vi-cmd-z ())

; busybox's modifying_cmds: the commands . can repeat
(%vi-busybox-keys repeats!
  (list #\a #\A #\c #\C #\d #\D #\i #\I #\J #\o #\O #\p #\P #\r #\R #\s
        #\x #\X #\< #\> #\~))

; the commands after which '' comes back
(%vi-busybox-keys jumps!
  (list #\: #\% #\{ #\} #\' #\G #\H #\L #\M #\z #\/ #\? #\N #\n))
