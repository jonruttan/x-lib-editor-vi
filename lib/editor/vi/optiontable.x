; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/optiontable.x -- what :set knows of each option
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's setops and the line :set alone shows are both a walk over the
; options it knows.  An Optiontable keeps them in the order they are shown:
; each its names, how it is set and how it is shown.  What an option stands at
; is the run's Options, which both are given.

(module editor/vi/optiontable)

(import editor/vi/options Options)

; a row is (NAMES SET SHOW)
(def %ot-names (fn (_ row) (first row)))
(def %ot-set (fn (_ row) (first (rest row))))
(def %ot-show (fn (_ row) (first (rest (rest row)))))

(def %ot-named?
  (fn (self names name)
    (match
      ((null? names) #f)
      ((str=? (first names) name) #t)
      (#t (self (rest names) name)))))

(def %ot-row
  (fn (self rows name)
    (match
      ((null? rows) ())
      ((%ot-named? (%ot-names (first rows)) name) (first rows))
      (#t (self (rest rows) name)))))

; ROWS with ROW where the option of its first name was, or at the end
(def %ot-with
  (fn (self rows row)
    (match
      ((null? rows) (list row))
      ((str=? (first (%ot-names (first rows))) (first (%ot-names row))) (pair row (rest rows)))
      (#t (pair (first rows) (self (rest rows) row))))))

; what each of ROWS shows, a space before each but the first
(def %ot-shown
  (fn (self rows options sep)
    (if (null? rows) ()
      (let ((s ((%ot-show (first rows)) options)))
        (if (str=? s "") (self (rest rows) options sep)
          (pair sep (pair s (self (rest rows) options " "))))))))

(def-class Optiontable ()
  (doc "The options :set knows, in the order it shows them: each its names, how it is set and how it is shown."
    (example "(let ((t (Optiontable make)) (o (Options make))) (t flag! (list \"expandtab\" \"et\") (Options et)) (t assign! o \"et\" #f ()) (t shown o))" "\"expandtab\"")
    (see flag!) (see option!) (see assign!) (see shown))

  rows      ; each (NAMES SET SHOW), in the order they are shown

  (static
    (method make (self)
      (doc "A table that knows no option."
        (returns Optiontable "New table")
        (example "((Optiontable make) shown (Options make))" ""))
      (new-from self (list 'rows ()))))

  (method copy (self)
    (doc "A table of its own with this one's options: one added to it is not added here."
      (returns Optiontable "New table")
      (example "(let ((t (Optiontable make))) (def u (t copy)) (u flag! (list \"number\" \"nu\") 256) (list (t shown (Options make)) (u shown (Options make))))" "(\"\" \"nonumber\")"))
    (new-from Optiontable (list 'rows (field 'rows))))

  (method option! (self (param names LIST "The option's names, the one it is known by first")
                        (param set CALLABLE "A function of the run's Options, whether `no` came before the name, and the value after =, () for none; its answer is whether the option takes that")
                        (param show CALLABLE "A function of the run's Options: the option as :set shows it, or \"\" to leave it out"))
    (doc "The option of NAMES, set by SET and shown by SHOW: in the place of the one its first name had, or after the rest."
      (returns Optiontable "self")
      (example "(let ((t (Optiontable make)) (o (Options make))) (t option! (list \"tabstop\" \"ts\") (fn (_ o no? value) (if (null? value) #f (do (o tabstop! 4) #t))) (fn (_ o) (if (= (o tabstop) 4) \"tabstop=4\" \"\"))) (list (t assign! o \"ts\" #f ()) (t assign! o \"ts\" #f \"4\") (t shown o)))" "(#f #t \"tabstop=4\")"))
    (set-field! 'rows (%ot-with (field 'rows) (list names set show)))
    self)

  (method flag! (self (param names LIST "The option's names, the one it is shown by first")
                      (param bit INTEGER "Its bit in the run's Options, one no other option has"))
    (doc "The option of NAMES, on or off: NAME turns BIT on and noNAME off, neither with a value."
      (returns Optiontable "self")
      (example "(let ((t (Optiontable make)) (o (Options make))) (t flag! (list \"number\" \"nu\") 256) (list (t assign! o \"nu\" #f ()) (t shown o) (t assign! o \"nu\" #t ()) (t shown o) (t assign! o \"nu\" #f \"1\")))" "(#t \"number\" #t \"nonumber\" #f)"))
    (def name (first names))
    (def noname (%str-concat (list "no" name)))
    (self option! names
      (fn (_ options no? value)
        (match
          ((not (null? value)) #f)
          (no? (do (options off! bit) #t))
          (#t (do (options on! bit) #t))))
      (fn (_ options) (if (options on? bit) name noname))))

  (method assign! (self (param options Options "The run's")
                          (param name STRING "An option's name, any of them")
                          (param no? BOOL "Whether `no` came before it")
                          (param value ANY "What followed =, a STRING, or () for none"))
    (doc "The option NAME set in OPTIONS."
      (returns BOOL "Whether there is one and it takes that")
      (example "((Optiontable make) assign! (Options make) \"nu\" #f ())" "#f"))
    (def row (%ot-row (field 'rows) name))
    (if (null? row) #f ((%ot-set row) options no? value)))

  (method shown (self (param options Options "The run's"))
    (doc "Every option as it stands in OPTIONS, a space between, for :set alone."
      (returns STRING "The options"))
    (%str-concat (%ot-shown (field 'rows) options ""))))

(provide editor/vi/optiontable Optiontable)
