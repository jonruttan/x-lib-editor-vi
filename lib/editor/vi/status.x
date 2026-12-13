; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/status.x -- the bottom line: a message waiting, the edit status
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's status_buffer, have_status_msg and last_status_cksum: the message
; waiting for the bottom line and whether it is in reverse video, the sum of
; the edit status last drawn, and the bottom line's text as last drawn.  The
; status line is asked for twice a key, as busybox's do_cmd and its edit loop
; each ask, and a send costs ~45 us where a plain call costs ~2: so a Status
; keeps its state in one vector of slots, its cells, and status-due answers
; what to draw from them with no send -- the message, or the edit status when
; its sum changed, or nothing.  The rest are methods, as they are rare.

(module editor/vi/status)

(import editor/screen Pane)
(import x/core/doors int+ int< int& str-byte-len str-byte-ref obj-make obj-ref obj-set!)

; the cells: a vector of six slots, slot 0 of the object holding its length
(def %st-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %st-text 0)      ; the message waiting
(def %st-have 1)      ; 0 none, 1 one waiting, 2 one waiting in reverse video
(def %st-last 2)      ; the sum of the edit status last drawn, () to draw it again
(def %st-bottom 3)    ; the bottom line's text as last drawn, without its video codes
(def %st-sum-text 4)  ; the text last summed
(def %st-sum 5)       ; its sum

(def %st-get (fn (_ c k) (obj-ref c (int+ k 1))))
(def %st-put! (fn (_ c k x) (obj-set! c (int+ k 1) x)))

(def %st-cells
  (fn (_)
    (def c (obj-make %st-vector 7))
    (obj-set! c 0 6)
    (%st-put! c %st-text "") (%st-put! c %st-have 0) (%st-put! c %st-last ())
    (%st-put! c %st-bottom "") (%st-put! c %st-sum-text "") (%st-put! c %st-sum 0)
    c))

; the sum of S's bytes from I, N so far: busybox's bufsum
(def %st-sum-from
  (fn (self s i n)
    (if (int< i (str-byte-len s))
      (self s (int+ i 1) (int+ n (int& (str-byte-ref s i) 255)))
      n)))

; S's sum, kept for the last S summed: the status line is the same text key
; after key, and a byte loop costs ~80 us
(def %st-bufsum
  (fn (_ c s)
    (if (str=? s (%st-get c %st-sum-text)) (%st-get c %st-sum)
      (let ((n (%st-sum-from s 0 0)))
        (%st-put! c %st-sum-text s)
        (%st-put! c %st-sum n)
        n))))

; busybox's show_status_line, less the drawing, on a Status's CELLS: the
; message waiting, in reverse video when it is bold, or the edit status EDIT
; answers when its sum changed since it was drawn, or () for nothing to draw.
; A message is shown once; one COLUMNS or wider comes as a one-item list, to
; wait for a Return.
(def status-due
  (fn (_ c edit columns)
    (def have (%st-get c %st-have))
    (if (int< 0 have)
      (let ((s (%st-get c %st-text)))
        (%st-put! c %st-last ())
        (%st-put! c %st-bottom s)
        (%st-put! c %st-have 0)
        (let ((out (if (= have 2) (Pane reverse s) s)))
          (if (int< (str-byte-len s) columns) out (list out))))
      (let ((s (edit)))
        (let ((sum (%st-bufsum c s))
              (last (%st-get c %st-last)))
          (if (if (null? last) #f (= sum last)) ()
            (do (%st-put! c %st-last sum)
                (%st-put! c %st-bottom s)
                s)))))))

(def-class Status ()
  (doc "busybox vi's bottom line: the message waiting and whether it is in reverse video, the sum of the edit status last drawn, and the line's text as last drawn."
    (example "(let ((s (Status make))) (s message! \"hi\") (list (s due (fn (_) \"edit\") 80) (s due (fn (_) \"edit\") 80) (s due (fn (_) \"edit\") 80)))" "(\"hi\" \"edit\" ())")
    (see due) (see cells) (see message!) (see stale!))

  cells     ; the state, a vector of slots status-due reads

  (static
    (method make (self)
      (doc "No message, the edit status to be drawn."
        (returns Status "New status")
        (example "((Status make) bottom)" "\"\""))
      (new-from self (list 'cells (%st-cells)))))

  (method cells (self)
    (doc "The state, for status-due: what a host asks for on every key, with no send. They are the same cells for the Status's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((s (Status make))) (s message! \"hi\") (eq? (s cells) (s cells)))" "#t"))
    (field 'cells))

  (method message! (self (param s STRING "A message"))
    (doc "S waits for the bottom line." (returns Status "self"))
    (%st-put! (field 'cells) %st-text s)
    (%st-put! (field 'cells) %st-have 1)
    self)

  (method bold! (self (param s STRING "A message"))
    (doc "S waits for the bottom line, in reverse video." (returns Status "self"))
    (%st-put! (field 'cells) %st-text s)
    (%st-put! (field 'cells) %st-have 2)
    self)

  (method stale! (self)
    (doc "The edit status drawn again, whatever its sum." (returns Status "self"))
    (%st-put! (field 'cells) %st-last ())
    self)

  (method bottom (self)
    (doc "The bottom line's text as last drawn." (returns STRING "The text"))
    (%st-get (field 'cells) %st-bottom))

  (method bottom! (self (param s STRING "The text"))
    (doc "The bottom line's text made S, as when a line is typed on it." (returns Status "self"))
    (%st-put! (field 'cells) %st-bottom s)
    self)

  (method due (self (param edit PROC "Answers the edit status") (param columns INTEGER "The screen's width"))
    (doc "status-due on this Status's cells: the message waiting, in reverse video when it is bold, or the edit status EDIT answers when its sum changed since it was drawn, or () for nothing to draw. A message is shown once; one COLUMNS or wider comes as a one-item list, to wait for a Return."
      (returns ANY "A STRING, a LIST of one, or ()")
      (example "(let ((s (Status make))) (s bold! \"wide\") (let ((d (s due (fn (_) \"\") 4))) (list (pair? d) (Str8 length (first d)) (s bottom))))" "(#t 11 \"wide\")"))
    (status-due (field 'cells) edit columns)))

(provide editor/vi/status Status status-due)
