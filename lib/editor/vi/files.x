; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/files.x -- the files vi edits and their names
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's current_filename and alt_filename (% and # on the ex line), the
; files the command line named with optind, the one being edited, and
; readonly_mode: 1 when a file was read read-only, 2 for -R, never cleared.

(module editor/vi/files)

(import x/core/doors int+ int- int|)

(def-class Files ()
  (doc "busybox vi's files: the name of the one edited and the one before, the command line's files and which is being edited, and whether they are read-only."
    (example "(let ((f (Files make))) (f args! (list \"a\" \"b\" \"c\")) (f rename! \"a\") (f rename! \"b\") (list (f name) (f alt) (f left)))" "(\"b\" \"a\" 2)")
    (see rename!) (see args!) (see left))

  name      ; the file edited, or ()
  alt       ; the one before it, or ()
  args      ; the files the command line named
  at        ; which of them is being edited
  readonly  ; 1 a file read read-only, 2 -R; never cleared

  (static
    (method make (self)
      (doc "No file, no name, nothing read-only."
        (returns Files "New files")
        (example "(null? ((Files make) name))" "#t"))
      (new-from self (list 'name () 'alt () 'args () 'at 0 'readonly 0))))

  (method name (self)
    (doc "The file edited, or ()." (returns STRING "A name, or ()"))
    (field 'name))

  (method alt (self)
    (doc "The file edited before it, or ()." (returns STRING "A name, or ()"))
    (field 'alt))

  (method label (self)
    (doc "The file as the status line shows it: its name, or No file, and [Readonly] when it is."
      (returns STRING "A label")
      (example "((Files make) label)" "\"No file\""))
    (def n (field 'name))
    (def l (if (null? n) "No file" n))
    (if (= (field 'readonly) 0) l (Str8 append l " [Readonly]")))

  (method rename! (self (param n STRING "A file name, or ()"))
    (doc "N names the file, the old name kept as the one before, as busybox's update_filename; the same name or none changes nothing."
      (returns Files "self"))
    (def old (field 'name))
    (if (null? n) ()
      (if (if (null? old) #t (if (str=? n old) #f #t))
        (do (set-field! 'alt old) (set-field! 'name n))
        ()))
    self)

  (method name! (self (param n STRING "A file name"))
    (doc "N names the file when it has none, and is the one before otherwise, as busybox's init_filename for :w and :r."
      (returns Files "self")
      (example "(let ((f (Files make))) (f name! \"x\") (f name! \"y\") (list (f name) (f alt)))" "(\"x\" \"y\")"))
    (if (null? (field 'name)) (set-field! 'name n) (set-field! 'alt n))
    self)

  (method args! (self (param l LIST "The files the command line named"))
    (doc "The command line's files made L." (returns Files "self"))
    (set-field! 'args l)
    self)

  (method count (self)
    (doc "How many files the command line named." (returns INTEGER "A count"))
    (List length (field 'args)))

  (method at (self)
    (doc "Which of the command line's files is being edited." (returns INTEGER "An index"))
    (field 'at))

  (method current (self)
    (doc "The command line's file being edited, or () when there are none." (returns STRING "A name, or ()"))
    (def l (field 'args))
    (if (null? l) () (List ref (field 'at) l)))

  (method left (self)
    (doc "How many of the command line's files are left after this one." (returns INTEGER "A count"))
    (int- (int- (List length (field 'args)) (field 'at)) 1))

  (method next! (self)
    (doc "The next file on." (returns Files "self"))
    (set-field! 'at (int+ (field 'at) 1))
    self)

  (method last! (self)
    (doc "Past the last file, so editing ends." (returns Files "self"))
    (set-field! 'at (List length (field 'args)))
    self)

  (method back! (self)
    (doc "Back to the file before, as :prev does: the next file on is the one before this."
      (returns Files "self"))
    (set-field! 'at (int- (field 'at) 2))
    self)

  (method rewind! (self)
    (doc "Back to the first, as :rew does: the next file on is the first."
      (returns Files "self"))
    (set-field! 'at -1)
    self)

  (method read-only? (self)
    (doc "Whether files are read-only, by -R or as read." (returns BOOL "True when they are")
      (example "(let ((f (Files make))) (f read-only! 2) (f read-only?))" "#t"))
    (not (= (field 'readonly) 0)))

  (method read-only! (self (param bit INTEGER "1 a file read read-only, 2 -R"))
    (doc "Files read-only, by BIT." (returns Files "self"))
    (set-field! 'readonly (int| (field 'readonly) bit))
    self))

(provide editor/vi/files Files)
