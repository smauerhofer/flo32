hello.scm: a first Scheme program in source blocks, to try (load u).

  make blocks FB=source/hello.scm FIRST=6000 PORT=COM4
  on the board:  6000 RECEIVE   then in Scheme:  (load 6000)
  (or in FORTH, with the Scheme loaded:  6000 SCM-LOAD)

The blocks are Scheme blocks (the format byte 1): blocks.py takes the
language from the extension .scm. 6000 is the app's block; it loads its
code (6002) once and then runs it.

@block title="hello" type=app
; hello: (load 6000) loads the code once, then says hello
(if (not (defined? 'hello)) (load 6002))
(hello)
@shadow
hello: a first Scheme program in blocks. (load 6000) loads block 6002
once (defined? 'hello tells), then (hello) runs it: a greeting, the
factorials of 0 .. 12 and a list made with quasiquote.
@block title="hello: code" type=part
; the code: hello and what it uses

(define (fact n)
  (if (= n 0) 1 (* n (fact (- n 1)))))

(define (facts n)                 ; (0! 1! ... n!)
  (if (< n 0) '() (append1 (facts (- n 1)) (fact n))))

(define (append1 l x)             ; l with x at its end
  (if (null? l) (list x) (cons (car l) (append1 (cdr l) x))))

(define (hello)
  (display "hello from Scheme blocks")
  (newline)
  (display "0! .. 12!: ")
  (write (facts 12))
  (newline)
  (let ((n 3))
    (write `(n is ,n and its square is ,(* n n))))
  (newline))
@shadow
fact     (fact n): n!, up to 12 (13! is beyond the fixnums)
facts    (facts n): the list (0! 1! .. n!)
append1  (append1 l x): a new list, l then x
hello    the greeting, the factorials, a quasiquote
