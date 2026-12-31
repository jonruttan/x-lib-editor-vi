# x-lib-editor-vi

The vi editor for [x-lang](https://github.com/jonruttan/x-lang), written in x:
busybox's vi (editors/vi.c), its screen, its keys and its messages, as a
library.

x-lib-editor-vi holds the bundle `editor-vi`. It is a library: it has modules
and no entry. A program imports `editor/vi/editor` and runs the editor on the
terminal:

```x
(import editor/vi/editor)
(Vi main (list "notes.txt"))
```

`Vi main` takes the command line as busybox's vi does: `-c CMD`, `-R`
(read-only), `-H` (the features), then the files to edit in turn. It answers
the exit status.

`Vi edit` runs the editor on a text, in a rectangle of a screen the program
already has, and answers the text:

```x
(Vi edit "Hello\n"
  (list (pair 'rect   (fn (_) (list 4 0 12 80)))  ; row, column, rows, columns
        (pair 'read   next-byte)                  ; blocks; nil at the end
        (pair 'ready? byte-within)                ; (byte-within MS)
        (pair 'write  put-escapes)
        (pair 'name   "Message")))                ; shown on the status line
```

`ZZ`, `:wq` and `:x` answer the text as edited. `:w` keeps it and goes on.
`:q` answers it as kept last, or as it was given, and is refused after a
change. `:q!` and `ZQ` answer what `:w` kept last, or nil. `:w NAME` writes a
copy to a file, and `:e NAME` takes a file's text into the field. When the
rectangle moves, `read` answers `'resize`.

## Using it

Installed under x's `bundles/` directory, an import of an `editor/vi/` module
finds it with nothing declared:

```sh
make install
```

A bundle that depends on it says so in its `bundle.xon`:

```x
(requires-bundle "editor-vi" "v0.1.0" "jonruttan/x-lib-editor-vi")
```

## Working on it

```sh
make check
```

## Licence

MIT No Attribution.
