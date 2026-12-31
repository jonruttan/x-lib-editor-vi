# @weight 1

vi on a text another program hands it, in a rectangle of that program's
screen.  busybox's vi has no such thing, so what ends the editing, what is
answered and where the drawing goes are this library's own; the keys and the
messages are vi's.

The terminal here is 8 rows by 30 columns, filled with dots before vi starts:
a dot gone outside the rectangle is something vi drew there.  The rectangle
is 4 rows by 20 columns with its corner at row 2, column 5, unless a case says
otherwise.

## the fixtures

### a host for vi

`host` runs `Vi edit` on a text with a script: a string is keys typed at once;
`'look` keeps the screen as it stands; `(move ROW COL ROWS COLS)` moves the
rectangle and answers `'resize`.  It shows what was answered, then each screen
kept.

```x
(def key-esc (bytes->str (list 27)))
(def key-cr (bytes->str (list 13)))
(def key-ctrl-c (bytes->str (list 3)))
(def colon (fn (_ s) (string-append ":" s key-cr)))
(def tt-grid ())
(def tt-r 0)
(def tt-c 0)
(def tt-looks ())
(def tt-row (fn (_ i) (string-append ".............................." "")))
(def tt-clear! (fn (_) (set! tt-grid (List map tt-row (List range 0 8))) (set! tt-looks ())))
(def tt-put!
  (fn (_ b)
    (vi-ptr-set! (vi-str->ptr (List ref tt-r tt-grid)) tt-c b 1)
    (set! tt-c (vi-min 29 (vi+ tt-c 1)))))
(def tt-erase!
  (fn (self c)
    (if (vi< c 30)
      (do (vi-ptr-set! (vi-str->ptr (List ref tt-r tt-grid)) c 32 1) (self (vi+ c 1)))
      ())))
(def tt-final
  (fn (self s i)
    (def b (byte-at s i))
    (if (match ((= b #\;) #t) ((= b #\?) #t) (#t (vi-in? b #\0 #\9))) (self s (vi+ i 1)) i)))
(def tt-semi (fn (self s i) (if (= (byte-at s i) #\;) i (self s (vi+ i 1)))))
(def tt-goto!
  (fn (_ s i k)
    (def m (tt-semi s i))
    (set! tt-r (vi- (vi-num-from s i m 0) 1))
    (set! tt-c (vi- (vi-num-from s (vi+ m 1) k 0) 1))))
(def tt-csi!
  (fn (_ s i k)
    (match
      ((= (byte-at s k) #\H) (tt-goto! s i k))
      ((= (byte-at s k) #\K) (tt-erase! tt-c))
      ((= (byte-at s k) #\J) (tt-erase! 0))
      (#t ()))
    (vi+ k 1)))
(def tt-write
  (fn (self s i)
    (if (vi< i (byte-len s))
      (match
        ((= (byte-at s i) 27) (self s (tt-csi! s (vi+ i 2) (tt-final s (vi+ i 2)))))
        ((vi< (vi& (byte-at s i) 255) 32) (self s (vi+ i 1)))
        (#t (do (tt-put! (byte-at s i)) (self s (vi+ i 1)))))
      ())))
(def tt-look!
  (fn (_)
    (set! tt-looks
      (pair
        (%str-concat
          (List append (List map (fn (_ r) (string-append r "\n")) tt-grid)
            (list "cursor " (cu-int->str tt-r) " " (cu-int->str tt-c) "\n")))
        tt-looks))))

(def host-at 0)
(def host-script ())
(def host-rect ())
(def host-env ())
(def host-read
  (fn (self)
    (def ev (if (null? host-script) () (first host-script)))
    (match
      ((null? host-script) ())
      ((str? ev)
        (if (vi< host-at (byte-len ev))
          (do (set! host-at (vi+ host-at 1)) (vi& (byte-at ev (vi- host-at 1)) 255))
          (do (host-next!) (self))))
      ((eq? ev (lit look)) (do (tt-look!) (host-next!) (self)))
      (#t (do (set! host-rect (rest ev)) (host-next!) (lit resize))))))
(def host-next! (fn (_) (set! host-at 0) (set! host-script (rest host-script))))
(def host-ready?
  (fn (_ ms)
    (if (null? host-script) #f
      (if (str? (first host-script)) (vi< host-at (byte-len (first host-script))) #f))))
(def host-getenv
  (fn (_ n)
    (def got (List filter (fn (_ e) (string=? (first e) n)) host-env))
    (if (null? got) () (rest (first got)))))
(def host-opts
  (fn (_)
    (list (pair (lit rect) (fn (_) host-rect))
          (pair (lit read) host-read)
          (pair (lit ready?) host-ready?)
          (pair (lit write) (fn (_ s) (tt-write s 0)))
          (pair (lit name) "Message")
          (pair (lit getenv) host-getenv))))
(def host-run
  (fn (_ text rect script)
    (tt-clear!)
    (set! host-at 0)
    (set! host-rect rect)
    (set! host-script script)
    (Vi edit text (host-opts))))
(def host-told
  (fn (_ got)
    (display (if (null? got) "dropped\n" (string-append got "--\n")))))
(def host
  (fn (_ text . script)
    (host-told (host-run text (list 2 5 4 20) script))
    (List for-each display (reverse tt-looks))))
(display "made")
```
---
    made

## leaving

### ZZ hands back the text as edited

```x
(host "one\ntwo\n" "iX" key-esc "ZZ")
```
---
```output
Xone
two
--
```

### ZZ with nothing changed hands back the text as given

```x
(host "one\n" "ZZ")
```
---
```output
one
--
```

### :wq hands it back

```x
(host "one\n" "x" (colon "wq"))
```
---
```output
ne
--
```

### :x hands it back

```x
(host "one\n" "x" (colon "x"))
```
---
```output
ne
--
```

### :q with nothing changed hands back the text as given

```x
(host "one\n" (colon "q"))
```
---
```output
one
--
```

### :q after a change is refused, and the editing goes on

The second x is typed after the refusal.

```x
(host "one\n" "x" (colon "q") "x" (colon "wq"))
```
---
```output
e
--
```

### :q! drops the text

```x
(host "one\n" "x" (colon "q!"))
```
---
```output
dropped
```

### ZQ drops it too

```x
(host "one\n" "x" key-esc "ZQ")
```
---
```output
dropped
```

### :w keeps the text and goes on; :q! after it hands back what was kept

```x
(host "one\n" "x" (colon "w") "x" (colon "q!"))
```
---
```output
ne
--
```

### :w, then :q with nothing changed since

```x
(host "one\n" "x" (colon "w") (colon "q"))
```
---
```output
ne
--
```

### the end of the input raises, with the text as it was

```x
(display
  (guard (e (list (Err label e) (Assoc get (lit text) (e data))))
    (host "one\n" "x")))
```
---
```output
(io ne
)
```

## the text

### a last line without a newline gets one

```x
(host "one" "ZZ")
```
---
```output
one
--
```

### no text is one empty line

```x
(host "" "ihi" key-esc "ZZ")
```
---
```output
hi
--
```

### a second edit starts from its own text

What the first kept and the way it left are not the second's.

```x
(do (host "one\n" "x" (colon "w") (colon "q!"))
    (host "two\n" "x" (colon "q!"))
    (host "three\n" (colon "q")))
```
---
```output
ne
--
dropped
three
--
```

### the text as given is not undone past

u takes back the change and no more: the text put in is no change of its own.

```x
(host "one\n" "x" "u" "u" (colon "wq"))
```
---
```output
one
--
```

## files

`/tmp/x-vi-field` is the file the cases read and write.

### :w NAME writes a copy, and the text is still to be kept

:q is refused after it, so what is answered is what :q! leaves: nothing.

```x
(do (proc-run (list "/bin/rm" "-f" "/tmp/x-vi-field"))
    (host "one\n" "x" (colon "w /tmp/x-vi-field") (colon "q") (colon "q!"))
    (display (file-read-all "/tmp/x-vi-field")))
```
---
```output
dropped
ne
```

### :wq NAME writes the copy and does not leave

```x
(do (proc-run (list "/bin/rm" "-f" "/tmp/x-vi-field"))
    (host "one\n" "x" (colon "wq /tmp/x-vi-field") "x" (colon "wq"))
    (display (file-read-all "/tmp/x-vi-field")))
```
---
```output
e
--
ne
```

### :w NAME on a file that is there is refused

```x
(do (file-write-all "/tmp/x-vi-field" "old\n")
    (host "one\n" (colon "w /tmp/x-vi-field") (colon "q"))
    (display (file-read-all "/tmp/x-vi-field")))
```
---
```output
one
--
old
```

### :r NAME reads a file in

```x
(do (file-write-all "/tmp/x-vi-field" "old\n")
    (host "one\n" (colon "r /tmp/x-vi-field") (colon "wq")))
```
---
```output
one
old
--
```

### :e NAME takes a file's text, and :w keeps it in the field

The file is as it was.

```x
(do (file-write-all "/tmp/x-vi-field" "old\n")
    (host "one\n" (colon "e /tmp/x-vi-field") "x" (colon "w") (colon "q"))
    (display (file-read-all "/tmp/x-vi-field")))
```
---
```output
ld
--
old
```

### :e NAME is a change

:q is refused after it.

```x
(do (file-write-all "/tmp/x-vi-field" "old\n")
    (host "one\n" (colon "e /tmp/x-vi-field") (colon "q") (colon "wq")))
```
---
```output
old
--
```

### :e of a file that is not there leaves the text

```x
(do (proc-run (list "/bin/rm" "-f" "/tmp/x-vi-field"))
    (host "one\n" (colon "e /tmp/x-vi-field") (colon "q")))
```
---
```output
one
--
```

### :e! goes back to the text as kept last

```x
(host "one\n" "x" (colon "w") "x" (colon "e!") (colon "q"))
```
---
```output
ne
--
```

### :! runs nothing

```x
(do (proc-run (list "/bin/rm" "-f" "/tmp/x-vi-field"))
    (host "one\n" (colon "!touch /tmp/x-vi-field") (colon "q"))
    (display (file-exists? "/tmp/x-vi-field")))
```
---
```output
one
--
#f
```

## the screen

### vi draws in its rectangle and nowhere else

Three rows of text and the status line, at row 2, column 5.

```x
(host "one\ntwo\n" (lit look) (colon "q"))
```
---
```output
one
two
--
..............................
..............................
.....one                 .....
.....two                 .....
.....~                   .....
.....- Message 1/2 50%   .....
..............................
..............................
cursor 2 5
```

### a refusal is on the status line

```x
(host "one\n" (colon "!ls") (lit look) (colon "q"))
```
---
```output
one
--
..............................
..............................
.....one                 .....
.....~                   .....
.....~                   .....
.....:! is not available .....
..............................
..............................
cursor 2 5
```

### the rectangle moves

What was drawn in the old one is the host's to clear; the change made before
it is still there.

```x
(host "one\ntwo\n" "x" (list (lit move) 0 0 3 12) (lit look) (colon "wq"))
```
---
```output
ne
two
--
ne          ..................
two         ..................
- Message [M             .....
.....two                 .....
.....~                   .....
.....- Message [Modified].....
..............................
..............................
cursor 0 0
```

### a command line wider than the rectangle shows its end

The line ends at the 19th column, the cursor on the 20th; nothing is drawn
past it.

```x
(host "one\n" ":s/one/abcdefghijklmnopqrstuvwxyz/" (lit look) key-cr (colon "wq"))
```
---
```output
abcdefghijklmnopqrstuvwxyz
--
..............................
..............................
.....one                 .....
.....~                   .....
.....~                   .....
.....ijklmnopqrstuvwxyz/ .....
..............................
..............................
cursor 5 24
```

### ^C goes to the top of the text, in command mode

The x after it is a command.

```x
(host "one\ntwo\n" "jiX" key-ctrl-c "x" (lit look) (colon "wq"))
```
---
```output
ne
Xtwo
--
..............................
..............................
.....ne                  .....
.....Xtwo                .....
.....~                   .....
.....- Message [Modified].....
..............................
..............................
cursor 2 5
```

## the environment

### EXINIT applies, and its :w and :q! are not the field's

```x
(do (set! host-env (list (pair "EXINIT" "w\nq!")))
    (host "one\n" "x" (colon "q!"))
    (set! host-env ()))
```
---
```output
dropped
```

### LINES and COLUMNS do not size it

```x
(do (set! host-env (list (pair "LINES" "8") (pair "COLUMNS" "30")))
    (host "one\n" (lit look) (colon "q"))
    (set! host-env ()))
```
---
```output
one
--
..............................
..............................
.....one                 .....
.....~                   .....
.....~                   .....
.....- Message 1/1 100%  .....
..............................
..............................
cursor 2 5
```

## what is refused

### a rectangle too small to draw in

```x
(display (guard (e (Err label e)) (host-run "one\n" (list 0 0 1 20) (list (colon "q")))))
```
---
    value

### an option missing

```x
(display (guard (e (Err label e)) (Vi edit "one\n" (list (pair (lit rect) (fn (_) (list 0 0 4 20)))))))
```
---
    value

### a second edit while one runs, and the first goes on

```x
(do (def inner ())
    (def looks-in
      (fn (_)
        (if (null? inner)
          (set! inner (guard (e (Err label e)) (Vi edit "two\n" (host-opts))))
          ())
        (host-read)))
    (tt-clear!)
    (set! host-at 0)
    (set! host-rect (list 2 5 4 20))
    (set! host-script (list "x" (colon "wq")))
    (host-told (Vi edit "one\n" (pair (pair (lit read) looks-in) (host-opts))))
    (display inner))
```
---
```output
ne
--
state
```
