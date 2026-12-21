; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/repeat.x -- the keys . replays
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's last_modifying_cmd, lmc_len, adding2q, dotcnt and ioq: the keys
; of the last command that changed the text, kept as they are typed, the
; count it had, and the keys . has given back to be read again.  Every key
; read asks whether to keep it or replay one, so a Repeat keeps its state in
; one vector of slots, its cells, and repeat-next, repeat-keep and
; repeat-quiet? answer from them with no send.  Starting, ending and
; replaying a record are methods, as they come once a command.

(module editor/vi/repeat)

(import x/core/doors int+ int- int< int& obj-make obj-ref obj-set!)

; the cells: a vector of five slots, slot 0 of the object holding its length
(def %rp-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %rp-keeping 0)   ; #t while a command's keys are being kept
(def %rp-kept 1)      ; the keys kept, newest first
(def %rp-len 2)       ; how many
(def %rp-count 3)     ; the count . gives the command
(def %rp-queue 4)     ; keys . has yet to replay and a NUL, or nil

(def %rp-max 128)     ; busybox's MAX_INPUT_LEN, its buffer's size

(def %rp-get (fn (_ c k) (obj-ref c (int+ k 1))))
(def %rp-put! (fn (_ c k x) (obj-set! c (int+ k 1) x)))

(def %rp-cells
  (fn (_)
    (def c (obj-make %rp-vector 6))
    (obj-set! c 0 5)
    (%rp-put! c %rp-keeping #f) (%rp-put! c %rp-kept ()) (%rp-put! c %rp-len 0)
    (%rp-put! c %rp-count 0) (%rp-put! c %rp-queue ())
    c))

; busybox's get_one_char, its first half, on a Repeat's CELLS: the next key .
; replays, or () when there is none or keys are being kept.  The replay ends
; at a NUL, as busybox's string does, and is not over until the NUL is read:
; the last key replayed does not start a new record.
(def repeat-next
  (fn (_ c)
    (def q (%rp-get c %rp-queue))
    (match
      ((%rp-get c %rp-keeping) ())
      ((null? q) ())
      ((= (first q) 0) (do (%rp-put! c %rp-queue ()) ()))
      (#t (do (%rp-put! c %rp-queue (rest q)) (first q))))))

; its second half: KEY, read from the terminal, kept as a byte while keys
; are being kept, unless the record is full, which forgets the command
(def repeat-keep
  (fn (_ c key)
    (if (%rp-get c %rp-keeping)
      (let ((n (%rp-get c %rp-len)))
        (if (int< n (int- %rp-max 2))
          (do (%rp-put! c %rp-kept (pair (int& key 255) (%rp-get c %rp-kept)))
              (%rp-put! c %rp-len (int+ n 1)))
          (do (%rp-put! c %rp-keeping #f) (%rp-put! c %rp-len 0))))
      ())
    key))

; whether a new record may start: no keys are being kept and none replayed
(def repeat-quiet?
  (fn (_ c)
    (if (%rp-get c %rp-keeping) #f (null? (%rp-get c %rp-queue)))))

(def-class Repeat ()
  (doc "busybox vi's . : the keys of the last command that changed the text, its count, and the keys given back to be read again."
    (example "(let ((r (Repeat make))) (r start! 120 0) (r stop!) (r play! (list 50)) (list (r count! 0) (r queue)))" "(1 (50 120 0))")
    (see start!) (see play!) (see cells))

  cells     ; the state, a vector of slots repeat-next, repeat-keep and repeat-quiet? read

  (static
    (method make (self)
      (doc "Nothing kept, nothing to replay."
        (returns Repeat "New repeat")
        (example "(null? ((Repeat make) queue))" "#t"))
      (new-from self (list 'cells (%rp-cells)))))

  (method cells (self)
    (doc "The state, for repeat-next, repeat-keep and repeat-quiet?: what a host asks on every key, with no send. They are the same cells for the Repeat's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((r (Repeat make))) (eq? (r cells) (r cells)))" "#t"))
    (field 'cells))

  (method start! (self (param key INTEGER "The command's key") (param count INTEGER "The count typed before it, or 0"))
    (doc "busybox's start_new_cmd_q: a new record, KEY its first key, and the count . gives it, at least 1."
      (returns Repeat "self")
      (example "(let ((r (Repeat make))) (r start! 120 3) (r count! 0))" "3"))
    (let ((c (field 'cells)))
      (%rp-put! c %rp-count (if (= count 0) 1 count))
      (%rp-put! c %rp-kept (list key))
      (%rp-put! c %rp-len 1)
      (%rp-put! c %rp-keeping #t))
    self)

  (method stop! (self)
    (doc "busybox's end_cmd_q, its keeping half: the keys read from now on are not kept."
      (returns Repeat "self"))
    (%rp-put! (field 'cells) %rp-keeping #f)
    self)

  (method clear! (self)
    (doc "No keys kept from now on and none left to replay, as a file is read; the record kept stays."
      (returns Repeat "self"))
    (%rp-put! (field 'cells) %rp-queue ())
    (%rp-put! (field 'cells) %rp-keeping #f)
    self)

  (method count! (self (param count INTEGER "The count typed before ., or 0"))
    (doc "The count . replays with: COUNT, kept for the next ., or the one kept when COUNT is 0. () when there is no record to replay."
      (returns ANY "An INTEGER, or ()")
      (example "(null? ((Repeat make) count! 4))" "#t"))
    (let ((c (field 'cells)))
      (if (= (%rp-get c %rp-len) 0) ()
        (do (if (= count 0) () (%rp-put! c %rp-count count))
            (%rp-get c %rp-count)))))

  (method play! (self (param digits LIST "The count's digits, as bytes"))
    (doc "The record given back to be read again, DIGITS before it and a NUL after."
      (returns Repeat "self"))
    (let ((c (field 'cells)))
      (%rp-put! c %rp-queue
        (List append digits (List append (List reverse (%rp-get c %rp-kept)) (list 0)))))
    self)

  (method queue (self)
    (doc "The keys left to replay, a NUL last, or ()." (returns LIST "The keys"))
    (%rp-get (field 'cells) %rp-queue)))

(provide editor/vi/repeat Repeat repeat-next repeat-keep repeat-quiet?)
