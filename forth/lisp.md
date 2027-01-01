# LISP on the flo32

The flo32 is made for FORTH, C and LISP. For LISP the processor has tagged values,
list opcodes, an allocation pointer with a heap limit that traps to the garbage
collector, and a stack of its own for the values the collector must find. On top of
that runs a **Scheme**, written in FORTH as an app on the SD card (`source/scheme.fb`,
blocks 5000 .. 5177).

This file is the whole picture: what the hardware gives (in short; the details are in
`../cpu/isa.md`, LISP), how to use the Scheme, and how it is built.

- [Getting started](#getting-started)
- [The Scheme so far](#the-scheme-so-far)
- [Values, call/cc, hash tables, string ports](#values-callcc-hash-tables-string-ports), [files](#files)
- [Macros](#macros)
- [Numbers](#numbers)
- [The hardware](#the-hardware)
- [Values](#values)
- [The heap and the garbage collector](#the-heap-and-the-garbage-collector)
- [The Lisp stack](#the-lisp-stack)
- [The reader and the printer](#the-reader-and-the-printer)
- [Eval](#eval)
- [The compiler](#the-compiler)
- [Saving your work](#saving-your-work)
- [Scheme source blocks](#scheme-source-blocks)
- [The words (SCHEMEV)](#the-words-schemev)
- [Errors](#errors)
- [Testing from FORTH](#testing-from-forth)
- [The plan](#the-plan)
- [Scheme in several tasks](#scheme-in-several-tasks)
- [Notes](#notes)

## Getting started

The Scheme needs the bitstream with the Lisp stack (LSP, LPUSH, LPOP: `../computer`,
`make board`) and the kernel that knows its exceptions (`forth.s`: exceptions 12, 13).

    make blocks FB=source/scheme.fb FIRST=5000 PORT=COM4
    on the board:   5000 RECEIVE      (once: the blocks stay on the card)
                    5000 LOAD

`5000 LOAD` loads the words once (blocks 5002 .. 5176; a second LOAD only starts it),
sets up the heap and starts the REPL, `SCHEME` (a word in FORTH: later just `SCHEME`):

    flo32 Scheme, (exit) to leave
    scheme> (+ 1 2)
    3
    scheme> (define (fact n)
    .. (if (= n 0) 1 (* n (fact (- n 1)))))
    fact
    scheme> (fact 12)
    479001600
    scheme> (define (count n) (if (= n 0) 'done (count (- n 1))))
    count
    scheme> (count 100000)
    done
    scheme> (let ((x 3) (y 4)) (list x y (* x y)))
    (3 4 12)
    scheme> (exit)
    back in FORTH

`scheme> ` asks for a datum, `.. ` for the rest of one that goes on over more lines.
What was read stays in the heap from one `SCHEME` to the next; `(save 6100)` keeps it on
the card: [saving your work](#saving-your-work). To load a changed
Scheme: a reset first (the old words would stay, and the app block loads only once).

## The Scheme so far

Steps 1 .. 4 of [the plan](#the-plan) are done: the values, the heap with its
collector, the symbol table, the reader, the printer, and the evaluator: the REPL
reads a datum, evaluates it in the global environment and writes its value (nothing
for an unspecified one, as after `(display "hi")`).
Of step 6 the primitives are done: [numbers](#numbers) of any size and with a point, bits, lists, `map`, vectors, characters,
strings, the [hardware and the input](#the-hardware-from-scheme), and any [FORTH
word](#forth-words-from-scheme) can be called ([one by one](#the-primitives-one-by-one)).
Step 7, [the compiler](#the-compiler), turns every procedure into flo32 code.

The dialect is Scheme: one namespace, `#t` / `#f` (only `#f` is false, `()` is
true), lexical closures and **proper tail calls**: a loop written as a recursion in a
tail position runs in constant space, however long. Symbols are case-folded to lower
case (`Define` is `define`), as in R5RS, so the keyboard's capitals do no harm.

**Special forms:**

| form | |
|---|---|
| `(quote d)`, `'d` | d itself |
| `(if c a)`, `(if c a b)` | a or b in the tail |
| `(define x e)`, `(define (f a ...) body ...)` | the global variable, or a local one inside a body; its value is the name |
| `(set! x e)` | a defined variable (a global must be defined first) |
| `(lambda (a b) body ...)`, `(lambda args ...)`, `(lambda (a . rest) ...)` | a closure |
| `(begin e ...)` | the last one's value |
| `(let ((v e) ...) body ...)` | a new frame |
| `(let f ((v e) ...) body ...)` | named `let`: f is the procedure `(lambda (v ...) body ...)`, called with the e; a loop when the body calls f in its tail |
| `(let* ((v e) ...) body ...)` | each e sees the v before it |
| `(letrec ((v e) ...) body ...)`, `letrec*` | the e (lambdas) see all the v; both work in order |
| `(do ((v init step) ...) (test e ...) command ...)` | a loop until test is true, then the e; a v without a step stays |
| `(cond (test e ...) ... (else e ...))` | a clause `(test)` gives the test's value; `(test => f)` calls f with it |
| `(case key ((d ...) e ...) ... (else e ...))` | the clause with a d that is `eqv?` to the key (so not strings); no `=>` here |
| `(when c e ...)`, `(unless c e ...)` | the e if c is true / false, else no value |
| `(guard (e clause ...) body ...)` | the body; an error in it: e is its value, and the clauses go on as `cond`'s: [catching errors](#catching-errors) |
| `(receive formals e body ...)`, `let-values`, `let*-values`, `define-values` | the values of e get names: [several values](#several-values) |
| `define-syntax`, `let-syntax`, `letrec-syntax`, `syntax-rules`, `define-macro` | [macros](#macros): forms of your own |
| `(and e ...)`, `(or e ...)` | the last one in the tail |
| `` `(a ,b ,@c) ``, `(quasiquote ...)` | a copy of the template: `,x` the value of x, `,@x` the elements of the list x spliced in; nested `` ` `` keep their own `,` (a level each); vectors are not walked |

These names are taken as an operator, `(when ...)`: a variable or a procedure of
the same name is not called.

**Primitives** (the global values of their names: a `define` can replace one):

| | |
|---|---|
| numbers | `+ - * quotient remainder modulo = < > <= >=`, `/`, `abs min max zero? positive? negative? odd? even? square gcd lcm expt`, `sqrt exp log sin cos tan asin acos atan`, `floor ceiling round truncate exact inexact`: integers of any size and decimal numbers ([numbers](#numbers)) |
| bits (SRFI 151) | `bitwise-and bitwise-ior bitwise-xor bitwise-not arithmetic-shift bit-count integer-length first-set-bit bit-set?` (`bit-count`: PCNT, `integer-length`, `first-set-bit`: CLZ) |
| pairs, lists | `car cdr caar cadr cdar cddr`, all of `caaar` .. `cdddr`, `cadddr cddddr`, `cons set-car! set-cdr! list length append reverse list-tail list-ref list-set! list-copy last make-list iota delete memq memv member assq assv assoc sort` |
| higher order | `map for-each` (of several lists), `apply`, `filter remove find any every`, `fold fold-left fold-right reduce` |
| predicates | `null? pair? list? not number? integer? exact? inexact? symbol? string? char? vector? boolean? procedure? eq? eqv? equal?` |
| vectors | `vector make-vector vector-length vector-ref vector-set! vector->list list->vector vector-copy vector-fill! vector-append vector-map vector-for-each` |
| characters | `char->integer integer->char`, `char=? char<? char>? char<=? char>=?`, `char-upcase char-downcase char-alphabetic? char-numeric? char-whitespace? char-upper-case? char-lower-case?` |
| strings | `string make-string string-length string-ref string-set! string-fill! substring string-copy string-append string->list list->string string-upcase string-downcase string-index string-contains`, `string=? string<? string>? string<=? string>=?`, `symbol->string string->symbol number->string string->number` |
| hash tables | `make-hash-table hash-table? hash-table-set! hash-table-ref` ...: [hash tables](#hash-tables) |
| values, escapes | `values call-with-values`, `call/cc call-with-current-continuation`: [below](#several-values) |
| output | `display write newline write-char write-string` |
| input | `read read-line read-char read-key char-ready? flush-keys key-down?` |
| string ports | `open-input-string open-output-string get-output-string with-output-to-string` ...: [string ports](#string-ports) |
| files | `open-input-file open-output-file call-with-output-file with-output-to-file file-exists? delete-file` ...: [files](#files) |
| the hardware | graphics, sprites, sound, mouse, time, `random`: [below](#the-hardware-from-scheme) |
| FORTH | `forth` (`(forth "WORD" x ...)`: [below](#forth-words-from-scheme)) |
| loading | `load` (`(load u)`: the Scheme text of block u and its chain; `(load "file")`: of a [file](#files)), `defined?` (`(defined? 'x)`: x has a global value) |
| saving | `save definitions definition forget-definition`: [saving your work](#saving-your-work) |
| errors | `error raise raise-continuable with-exception-handler error-object? error-object-message error-object-irritants dynamic-wind`: [catching errors](#catching-errors) |
| the rest | `eval`, `interaction-environment`, `gensym`, `macroexpand`, `exit`, `gc` (collects; the bytes free), `compile-code compiled?`: [the compiler](#the-compiler) |
| tasks | `spawn join kill yield tasks current-task task? task-done? lock-screen unlock-screen`: [tasks](#tasks-from-scheme) |

### The primitives one by one

`n` a [number](#numbers), `i` an integer, `k` a fixnum >= 0, `x` any value, `l` a list, `v` a vector, `s` a
string, `c` a character, `f` a procedure; `...` any number more. The block is the one
that defines it (`DEFPRIM`).

| primitive | arguments | gives | block |
|---|---|---|---|
| `+` `*` | n ... | the sum, the product (`(+)` 0, `(*)` 1) | 5038 |
| `-` | n n ... | the difference; `(- n)` the negation | 5038 |
| `quotient` `remainder` `modulo` | i i | truncated quotient and remainder; `modulo` floored | 5038 |
| `/` | n n ... | the quotient, an integer when it comes out even: `(/ 6 3)` 2, `(/ 1 3)` 0.333333333; `(/ n)` 1 / n | 5054 |
| `=` `<` `>` `<=` `>=` | n n ... | #t when it holds for each neighbouring pair | 5038 |
| `abs` | n | the absolute value | 5042 |
| `min` `max` | n n ... | the smallest, the largest | 5042 |
| `zero?` `positive?` `negative?` `odd?` `even?` | n | #t / #f | 5042 |
| `square` | n | n * n | 5042 |
| `gcd` `lcm` | i ... | the greatest common divisor (`(gcd)` 0), the least common multiple (`(lcm)` 1), >= 0 | 5042 |
| `expt` | n n2 | n to the power n2; exact for integers, n2 >= 0 | 5058 |
| `sqrt` | n | the root: an integer when it is one: `(sqrt 16)` 4, `(sqrt 2)` 1.41421356 | 5054 |
| `exp` `log` | n / n [base] | e to the power n; the natural logarithm, or the one to a base | 5058 |
| `sin` `cos` `tan` `asin` `acos` | n | angles in radians | 5058 |
| `atan` | n [n2] | the angle whose tangent is n; with n2 the angle of the point (n2, n), -pi .. pi | 5058 |
| `floor` `ceiling` `truncate` `round` | n | down, up, to 0, to the nearest (a half: the even one); a decimal number stays one: `(floor 2.5)` 2.0 | 5054 |
| `exact` `inexact` `inexact->exact` `exact->inexact` | n | an integer of a decimal number without a fraction (else an error: round it first); a decimal number. The names with an arrow are the older ones for the same | 5054 |
| `integer?` `exact?` `inexact?` | x / n | has it no fraction (2.0 has none); is n an integer in the memory; a decimal number | 5054 |
| `bitwise-and` `bitwise-ior` `bitwise-xor` | n ... | the bits combined (`(bitwise-and)` -1, the others 0) | 5044 |
| `bitwise-not` | n | -n - 1 | 5044 |
| `arithmetic-shift` | i k | i * 2^k, k < 0: rounded down; any size, the other bit operations take fixnums | 5044 |
| `bit-count` | n | the 1 bits of n >= 0, the 0 bits of n < 0 (PCNT) | 5044 |
| `integer-length` | n | the bits n needs without its sign: `(integer-length 255)` 8 (CLZ) | 5044 |
| `first-set-bit` | n | the number of the lowest 1 bit, -1 for 0 | 5044 |
| `bit-set?` | k n | #t when bit k of n is 1 | 5044 |
| `car` `cdr` | pair | its car, its cdr | 5040 |
| `caar` `cadr` `cdar` `cddr` `caaar` `caadr` `cadar` `caddr` `cdaar` `cdadr` `cddar` `cdddr` `cadddr` `cddddr` | pair | car and cdr combined, the last letter first: `(cadr x)` is `(car (cdr x))` | 5064 |
| `cons` | x x2 | a new pair | 5040 |
| `set-car!` `set-cdr!` | pair x | changes the pair | 5040 |
| `list` | x ... | a new list of them | 5040 |
| `length` | l | its number of elements | 5040 |
| `append` | l ... x | a list of the elements of each, then the last (not copied) | 5046 |
| `reverse` | l | a new list, reversed | 5046 |
| `list-tail` | l k | l after k cdrs | 5046 |
| `list-ref` | l k | element k (0: the first) | 5046 |
| `memq` `memv` `member` | x l | the first tail of l whose car is x (`eq?`, `eqv?`, `equal?`), else #f | 5046 |
| `assq` `assv` `assoc` | x l | the first pair of the list l whose car is x, else #f | 5046 |
| `map` | f l ... | a new list of `(f x ...)`, an x from each list, to the end of the shortest | 5078 |
| `for-each` | f l ... | `(f x ...)`, in order; no value | 5078 |
| `filter` `remove` | p l | the elements x for which `(p x)` is true / #f | 5078 |
| `fold` | p x l | acc, x at first, becomes `(p e acc)` for each element e | 5078 |
| `fold-left` `fold-right` | p x l | `(p acc e)` from the first on; `(p e acc)` from the last on | 5078 |
| `reduce` | p x l | `fold` that starts with l's first element; x if l is () | 5078 |
| `find` | p l | the first element with `(p e)` true, else #f | 5080 |
| `any` `every` | p l | the first true `(p e)`, else #f; the last `(p e)`, #f at the first #f | 5080 |
| `delete` | x l | a copy without the elements `equal?` to x | 5080 |
| `list-copy` `last` | l | a copy; the last element | 5080 |
| `list-set!` | l k x | sets element k | 5080 |
| `make-list` | k [x] | k times x (0 without it) | 5080 |
| `iota` | k [n [n2]] | k numbers from n (0), n2 (1) apart | 5080 |
| `sort` | l/v p | a new list / vector in order, `(p a b)`: a before b; stable; 4000 numbers in 1.1 s | 5082 |
| `apply` | f x ... l | f called with the x and the elements of l | 5078 |
| `null?` `pair?` `list?` `number?` `symbol?` `string?` `char?` `vector?` `boolean?` `procedure?` | x | #t / #f (`list?`: a proper list) | 5040 .. 5048 |
| `not` | x | #t for #f, else #f | 5040 |
| `eq?` `eqv?` | x x2 | the same value; `eqv?` also finds equal large integers and equal decimal numbers the same, `eq?` does not | 5040 |
| `equal?` | x x2 | the same, or lists, strings and vectors with equal parts | 5040 |
| `vector` | x ... | a new vector of them | 5048 |
| `make-vector` | k [x] | a new vector of k elements, each x (0 without it) | 5048 |
| `vector-length` | v | its number of elements | 5040 |
| `vector-ref` | v k | element k | 5040 |
| `vector-set!` | v k x | sets element k | 5048 |
| `vector->list` `list->vector` | v / l | the elements as a new list / vector | 5048 |
| `vector-copy` | v [k [k2]] | a new vector of the elements k .. k2 - 1 | 5082 |
| `vector-fill!` | v x [k [k2]] | x into the elements k .. k2 - 1 | 5082 |
| `vector-map` `vector-for-each` | f v ... | as `map`, `for-each`; `vector-map` gives a vector | 5082 |
| `vector-append` | v ... | a new vector of them all | 5082 |
| `char=?` `char<?` `char>?` `char<=?` `char>=?` | c c2 ... | #t when it holds for each neighbouring pair, by the codes | 5084 |
| `char-upcase` `char-downcase` | c | the capital, the small letter (Latin-1) | 5084 |
| `char-alphabetic?` `char-numeric?` `char-whitespace?` `char-upper-case?` `char-lower-case?` | c | #t / #f | 5084 |
| `char->integer` `integer->char` | c / k | the code 0 .. 255, the character | 5048 |
| `string-length` | s | its number of characters | 5048 |
| `string-ref` | s k | character k | 5048 |
| `string=?` `string<?` `string>?` `string<=?` `string>=?` | s s2 ... | as the characters' | 5084 |
| `make-string` `string` | k [c] / c ... | a new string: k times c (a blank), or of the c | 5086 |
| `string-set!` `string-fill!` | s k c / s c | change the string itself | 5086 |
| `string->list` `list->string` | s [k [k2]] / l | its characters as a list, a string of them | 5086 |
| `string-upcase` `string-downcase` | s | a new string | 5086 |
| `string-index` `string-contains` | s c / s s2 | where the first c, the first s2 is in s, else #f | 5086 |
| `substring` `string-copy` | s k k2 / s [k [k2]] | a new string of characters k .. k2 - 1 (`string-copy`: all of s without k, k2) | 5052 |
| `string-append` | s ... | a new string of them all | 5052 |
| `symbol->string` `string->symbol` | sym / s | its name (a copy); the symbol of that name (the case kept) | 5052 |
| `number->string` | n [radix] | its digits (radix 2 .. 36, 10 without it; a decimal number always in 10) | 5052 |
| `string->number` | s [radix] | the number it reads as (radix 2 .. 36, 10 without it), else #f | 5090 |
| `interaction-environment` | | the global environment, for `eval` | 5100 |
| `forth` | name x ... | runs the FORTH word name, the x on its stack: [FORTH words](#forth-words-from-scheme) | 5072 |
| `eval` | x [env] | x evaluated in the global environment; `(interaction-environment)` for env; interpreted, but a `define` is compiled | 5132 |
| `compile-code` | x | `#f`: from now on only interpret, `#t`: compile again | 5132 |
| `compiled?` | x | is x a compiled procedure? | 5132 |
| `gensym` | | a new symbol that no name read is the same as | 5100 |
| `macroexpand` | x | the form x after its macro (and the macro of the result ...) | 5100 |
| `display` `write` | x [port] | x shown as the printer shows it: strings and characters as they are / as the reader reads them back; into the [port](#string-ports) when there is one | 5154 |
| `newline` | [port] | a new line | 5154 |
| `write-char` `write-string` | c / s [port] | a character, a string, as they are | 5154 |
| `values` `call-with-values` | x ... / f f2 | [several values](#several-values) | 5138 |
| `call/cc` `call-with-current-continuation` | f | `(f k)`: [call/cc](#callcc) | 5140 |
| `load` | k | reads and evaluates the Scheme blocks from block k (its chain) | 5060 |
| `save` | k ['name ...] | writes the kept definitions into Scheme blocks from block k on: [saving your work](#saving-your-work) | 5166 |
| `definitions` | - | the names of the kept definitions, in order | 5160 |
| `edit` | ['name ...] | the definitions in the block editor, evaluated afterwards: [changing a definition](#changing-a-definition) | 5168 |
| `definition` | 'name | its text, a string | 5160 |
| `forget-definition` | 'name | not kept any more | 5160 |
| `defined?` | sym | #t when the symbol has a global value | 5060 |
| `error` | x x2 ... | raises an error object: x the message, the others its irritants | 5076 |
| `raise-continuable` | x | as `raise`; the handler's value is its value | 5076 |
| `with-exception-handler` | f thunk | thunk's value; what is raised in it goes to `(f x)`: [catching errors](#catching-errors) | 5076 |
| `gc` | | collects; the bytes free | 5040 |
| `exit` | | the REPL ends after this datum: back to FORTH; in a [task](#tasks-from-scheme): ends it | 5136 |

An argument of the wrong type is an error (`not a number`, `not a pair`, `not a
vector`, `not a string`, `not a list`, `index out of range`, ...); where a small integer
is wanted (an index, a size, a coordinate) another number is `not a small integer`. Any
of them can be replaced by a `define` of its name.

### The hardware from Scheme

The arguments are fixnums, in the order of the FORTH word (`reference.md`, COMPUTER);
a wrong number of them, or one that is not a number, is an error. x 0 .. 639, y
0 .. 479; a colour 0 .. 255 ($VH: V the brightness 0 .. 11, H the hue; from 192 on LCARS's; `PALETTE`). Blocks
5066 .. 5070.

| primitive | what | FORTH |
|---|---|---|
| `(graphics)` `(text)` `(layer-all n)` `(layer-xy n col row)` `(layer n)` | what the blocks show: 0 text .. 3; text written makes its block text again | `GRAPHIC TEXT LAYER-ALL LAYER-XY! LAYER!` |
| `(clear-graphics)` | every pixel the paper colour | `CLG` |
| `(plot x y c)` `(pixel x y)` | set a pixel; its colour | `P! P@` |
| `(line x0 y0 x1 y1 c)` `(rect x y w h c)` `(fill-rect x y w h c)` | a line, an outline, a filled rectangle; all cut to the screen | `P-LINE P-RECT G-RECT` |
| `(palette! n r g b)` `(palette-reset)` | colour n (0 .. 255 each); all as at the start | `PAL! PAL-START` |
| `(cls)` `(page)` `(at-xy col row)` `(text-color ink paper)` | the text | `CLS PAGE AT-XY COLOURS` |
| `(pattern-fill! c p)` `(pattern-pixel! c col row p)` `(pattern-grab! x y p)` | sprite pattern p (0 .. 31, 16 x 16; colour 0 transparent) | `PATTERN-FILL PATTERN-PIXEL! GRAB` |
| `(pattern! p c "..##.." ...)` | up to 16 rows as strings: a blank or `.` leaves the pixel, any other character gives it the colour c; a call for each colour | |
| `(sprite x y p n)` `(sprite-xy! x y n)` `(sprite-x n)` `(sprite-y n)` | sprite n (0 .. 31) shows pattern p at x y; move it; where it is | `SPRITE SPRITE-XY! SPRITE-XY@` |
| `(sprite-pattern! p n)` `(sprite-on n)` `(sprite-off n)` `(sprites-off)` | | `SPRITE-PATTERN SPRITE-ON SPRITE-OFF SPRITES-OFF` |
| `(sprite-flip! h v n)` `(sprite-double! wide high n)` | h v wide high: #t or #f | `SPRITE-SET SPRITE-CLEAR` |
| `(sprites-hold)` `(sprites-show)` `(frame-wait)` | changes shown together; the next frame | the same |
| `(sprite-hits)` | since the last one: a list of the sprites that touched a sprite, and one of those that touched the background: `((0 3) (5))` | `COLLISIONS` |
| `(tone hz ms)` `(note hz ms)` `(tone?)` `(beep)` `(sound-off)` | `tone` goes on by itself, `note` waits for its end | the same |
| `(loudness! n)` `(volume! left right)` | 0 .. 32767; 0 .. 65535 (32768 at the start) | `LOUDNESS GAIN!` |
| `(mouse-on)` `(mouse-off)` `(mouse-show)` `(mouse-hide)` `(mouse-xy! x y)` | the pointer is sprite 0, pattern 31 | the same |
| `(mouse-x)` `(mouse-y)` `(mouse-wheel)` `(mouse-button? n)` `(mouse-click? n)` | button 0 left, 1 right, 2 middle: held now, pressed since the last look | the same |
| `(sleep ms)` `(millis)` `(frames)` | wait; the ms, the frames since COLD (0 again after 2^29) | `MS MILLIS FRAMES` |
| `(time)` `(date)` `(now)` | `(hour min sec)`, `(year month day)`, the seconds since 2020-01-01 | `TIME@ DATE@ NOW` |
| `(random n)` `(random-seed! n)` | 0 .. n - 1; the same numbers again from the same seed | |
| `(button? n)` | the board's button n (2: S2) pressed since the last look | `BUTTON?` |

The input:

| primitive | what |
|---|---|
| `(read-line [port])` | without a [port](#string-ports): a line typed, with echo, as a string (255 characters at most) |
| `(read [port])` | a datum typed, over more lines if it needs them; the rest of the last line is dropped |
| `(read-char [port])` | waits for a character, without echo; Enter is `#\newline` |
| `(read-key)` | the same, and the other keys as symbols: `up down left right home end ins del pgup pgdn f1 .. f12` |
| `(char-ready?)` `(flush-keys)` | a key waits; drop those that wait |
| `(key-down? k)` | the key is held now: a character, `'up 'down 'left 'right`, or a USB code; the board's keyboard only, not the serial terminal |

    (define (move x)                       ; a block follows Left and Right; q ends
      (sprite-xy! x 200 1) (frame-wait)
      (cond ((key-down? #\q) (sprites-off))
            ((key-down? 'left) (move (- x 2)))
            ((key-down? 'right) (move (+ x 2)))
            (else (move x))))
    (pattern-fill! 161 1)  (sprite 300 200 1 1)  (move 300)

### FORTH words from Scheme

`(forth name x ...)` calls any FORTH word: name a string or a symbol, in any case,
found in the search order (FORTH and COMPUTER, and what is defined there later).

| x | on the FORTH stack | | results | the value |
|---|---|---|---|---|
| integer, up to 32 bits | the number | | none | unspecified |
| character | its code | | one | an integer |
| `#t` `#f` | -1, 0 | | more | a list, in the order of the stack comment |
| string | a n (a copy, there until the next `forth`) | | | |

    (forth "/MOD" 17 5)                    (2 3)
    (forth "EVALUATE" ": SQ DUP * ;")      a new FORTH word
    (forth "SQ" 7)                         49
    (define (box x y w h c) (forth 'g-rect x y w h c))

A flag comes back as -1 or 0, and both are true in Scheme: `(not (= 0 (forth ...)))`. A
cell is taken as a number with a sign, `(forth "@" a)` too. **Nothing is checked**: a
wrong address or a compiling word (`IF`) can stop the board; a primitive above is the
safe way. A word's THROW ends the evaluation (`FORTH error n`).

**A hardware word as a primitive of its own**, checked for the number of its arguments
and faster (no search by name): `' G-RECT 5 HW! fill-rect` in the Scheme's blocks; `HW!`
for a word without a result, `HW?` for a flag, `HW@` for a number (block 5066).

## Values, call/cc, hash tables, string ports

### Several values

    (define (div n d) (values (quotient n d) (remainder n d)))
    (receive (q r) (div 100 7) (list q r))                        (14 2)
    (let-values (((a b) (div 9 2)) ((c) 5)) (list a b c))         (4 1 5)

| form | |
|---|---|
| `(values x ...)` | gives them all; `(values x)` is x |
| `(call-with-values f g)` | f called without arguments, then g with its values |
| `(receive formals e body ...)` | formals as `lambda`'s: `(a b)`, `(a . rest)`, `all` |
| `(let-values ((formals e) ...) body ...)` | the e are all evaluated outside; `let*-values`: each sees the names before it |
| `(define-values formals e)` | global names, or local ones in a body |

Another number of values than names is an error, "wrong number of values". The bodies
are in a tail position. Several values are one object (type 9) that these forms take
apart: put into a variable it stays whole and prints as `#<values 14 2>`.

The four forms are macros made in FORTH (`(macroexpand '(receive (a) 1 a))` shows it),
so the interpreter and the compiler know them without more, and a name of your own
may take their place.

### call/cc

`(call/cc f)`, or `call-with-current-continuation`, calls f with a procedure k: `(k x)`
leaves everything that was begun since, however deep, and x is what the `call/cc`
gives. `(k x y)` gives several values.

    (define (first-even l)
      (call/cc (lambda (return)
        (for-each (lambda (x) (if (even? x) (return x))) l)
        #f)))
    (first-even '(1 3 4 5))                                       4

**It only jumps out.** Once the `call/cc` has given its value, k is an error, "call/cc:
its call has ended"; a k of another task is one, too. So no generators that go back in:
a task does that (`spawn`, `yield`). On the way out the after thunks of `dynamic-wind`
run, `guard` lets the jump pass, and what `with-output-to-string` or `load` changed is
put back.

**How.** k is a compiled procedure whose code is `K-JUMP`: it puts (k . value) into the
task's ERR-OBJ and THROWs -302. Each `P-CALL/CC` on the way CATCHes it and looks whether
the k is its own. A jump takes some 36 us; as with `guard`, each open `call/cc` takes
room on the return stack: the body is not in a tail position.

### Hash tables

    (define h (make-hash-table))
    (hash-table-set! h "one" 1)
    (hash-table-ref/default h "one" 0)                            1
    (hash-table-update!/default h 'n (lambda (x) (+ x 1)) 0)

| primitive | |
|---|---|
| `(make-hash-table [same?])` | an empty table; same? is `equal?` (without it), `string=?`, `=`, `char=?`, or `eq?`, `eqv?` |
| `(hash-table-set! t key x)` | |
| `(hash-table-ref t key [thunk])` | the value; no such key: what the thunk gives, else the error "no such key" |
| `(hash-table-ref/default t key x)` | the value, else x |
| `(hash-table-contains? t key)`, `hash-table-exists?` | #t / #f |
| `(hash-table-delete! t key)` `(hash-table-clear! t)` | one key (that may be missing), all |
| `(hash-table-update! t key f [thunk])` | the value becomes `(f value)`; the thunk gives the one of a new key |
| `(hash-table-update!/default t key f x)` | the same, x for a new key |
| `(hash-table-size t)` | the number of keys |
| `(hash-table-keys t)` `(hash-table-values t)` `(hash-table->alist t)` | new lists, in no particular order |
| `(hash-table-walk t f)` | `(f key value)` for each; f may change the table |
| `(hash-table-copy t)` `(alist->hash-table l [same?])` | new tables; of equal keys in l the first counts |
| `(hash-table? x)` | |

The names are SRFI 69's. An access takes about 50 us, however large the table (measured
with 10,000 keys, the loop around it included). A list, vector or string that is a key
of an `equal?` table must not be changed meanwhile.

**How.** A vector of lists of (key . value), doubled when there are twice as many keys.
An `equal?` table hashes what a key consists of; an `eq?` table hashes a pair or an
object by its address, and the GC moves it: the table keeps the number of the GC
(`#GC`), and after another GC the next access first sorts the entries anew (`SYNC`: 11
ms for 2000 keys), without allocating and with the break key held.

### String ports

    (with-output-to-string (lambda () (display "x = ") (write 'a)))     "x = a"
    (define p (open-input-string "(a b) 42 rest"))
    (read p)                                                      (a b)
    (read p)                                                      42

| primitive | |
|---|---|
| `(with-output-to-string thunk)` | a string of all that the thunk writes |
| `(call-with-output-string f)` | `(f port)`: a string of what it writes to the port |
| `(open-output-string)` `(get-output-string port)` | a port to write to; its string so far |
| `(open-input-string s)` | a port that reads (a copy of) s |
| `display write newline write-char write-string` | with the port as last argument |
| `(read port)` `(read-line port)` `(read-char port)` `(peek-char port)` `(read-string k port)` | the next datum, line (without its newline), character (`peek-char` leaves it there), at most k characters; at the end `#<eof>` |
| `(eof-object? x)` `(eof-object)` | |
| `(current-output-port)` `(current-input-port)` | the port of the screen and the keys; within `with-output-to-string` the output is its string's |
| `port? input-port? output-port?`, `close-port close-input-port close-output-port` | closing does nothing to a string's port: the GC takes it; a [file's](#files) must be closed |

`with-output-to-string` catches FORTH's words as well: `(with-output-to-string (lambda
() (forth "WORDS")))`. It holds for its own task: another task goes on writing to the
screen. An error, Ctrl-C or a `call/cc` in the thunk ends it, and the text is lost.
`(display x p)` with the p that `(current-output-port)` gave outside still reaches the
screen. A CR LF, as FORTH's `CR` sends, becomes one newline. `peek-char` and
`read-string` need a string's or a file's port.

**How.** Everything that is written goes through the task's `'EMIT` (`memory.md`): while a
port is written to, `S-EMIT` is there and puts the characters into the port's string,
which doubles when it is full. `read` gives the reader the string's lines instead of
typed ones (`PORT-REFILL`), so a datum may go over any number of them.

### Files

The files of the card (`README.md`, Files), with the names and the paths they have there:

    (call-with-output-file "notes.txt"
      (lambda (p) (write '(a b) p) (newline p) (display "second line" p)))
    (call-with-input-file "notes.txt"
      (lambda (p) (let* ((x (read p)) (l (read-line p))) (list x (read-line p)))))
                                                              ((a b) "second line")
    (with-output-to-file "words.txt" (lambda () (forth "WORDS")))
    (load "prog.scm")

| primitive | |
|---|---|
| `(call-with-output-file name f [append?])` | `(f port)`: what it writes to the port becomes the file; the value is f's |
| `(call-with-input-file name f)` | `(f port)`: the port reads the file; the value is f's |
| `(with-output-to-file name thunk [append?])` | all that the thunk writes becomes the file |
| `(open-output-file name [append?])` `(open-input-file name)` | the port alone: `close-port` it |
| `(close-port port)` | also `close-input-port close-output-port`: what was written is the file from now on |
| `(flush-output-port [port])` | the same, but the port stays open |
| `(file-exists? name)` | a file or a directory (one still being written is not there yet) |
| `(delete-file name)` | FORTH's `UNDELETE` brings it back |
| `(load "name")` | the Scheme text in a file, each datum evaluated; files may load others |

All that takes a string's port takes a file's: `read read-line read-char peek-char
read-string` and `display write newline write-char write-string`. `(read-string 1000000 p)`
is the whole rest of a file. Lines may end with LF or CR LF, and be of any length.

With `#t` for `append?` the file is written on at its end (a new one, if it is not there):
`(call-with-output-file "log.txt" (lambda (p) (write x p) (newline p)) #t)`. Only its end is
copied, so it takes no longer for a long file.

**An older file with that name stays until the port is closed.** An error or Ctrl-C in
`call-with-output-file` or `with-output-to-file` leaves it as it was; a `call/cc` out of
them closes the port as usual. With `open-output-file` nobody does that for you: as long
as the port is not closed there is no new file, its name is taken ("the file is open
already"), and it is one of the 8 files that can be open. A port that is lost without
`close-port` stays open until `COLD`: the GC does not close it.

An error in a loaded file says where: `in file prog.scm line 12`, the line at which the
datum read last ends. The definitions of a file are not kept for `(save u)`: their text
is in the file. There is no `with-input-from-file`.

**How.** A file's port is a string's port whose string is only a piece of the file: 1 KB
not written yet (`SPILL` gives it to `WRITE-FILE`), or 2 KB that were read (`MORE?`: what
is left and the next piece; more for a line or a `read-string` that is longer). The file
system's words never PAUSE, so they may work on strings in the heap.

## Macros

A macro is a form of your own: it gets its arguments as they are written, not their
values, and gives the form to evaluate in its place.

    (define-syntax swap!
      (syntax-rules ()
        ((_ a b) (let ((tmp a)) (set! a b) (set! b tmp)))))

    (define-syntax while
      (syntax-rules ()
        ((_ test body ...) (let loop () (when test body ... (loop))))))

    (define-syntax for
      (syntax-rules (in)
        ((_ x in l body ...) (for-each (lambda (x) body ...) l))))

    (for x in '(1 2 3) (display x))

| form | |
|---|---|
| `(define-syntax name (syntax-rules (literal ...) (pattern template) ...))` | the name becomes a macro; in a body, a local one |
| `(let-syntax ((name rules) ...) body ...)`, `letrec-syntax` | local macros; both the same: each macro sees all of them |
| `(define-macro (name arg ...) body ...)` | the body runs with the forms as its arguments and gives the new form, e.g. by quasiquote |
| `(macroexpand 'form)` | shows what a use becomes: the first thing to try when a macro is wrong |

**Patterns.** The rules are tried in order. A name takes any form, `_` too without
keeping it; a literal only the same name; `x ...` any number of forms, and more may
follow it (`(a ... z)`, `(a b . rest)`); lists inside lists, with their own `...`. The
first item, the macro's name, is not looked at. In the template `x ...` gives them all
back, `(v e) ...` one list for each; `(... ...)` is a `...` itself (a macro that defines a
macro), and `(syntax-rules ::: () ...)` uses another name for it. Not there: `x ... ...`
in a template, and a vector in a pattern takes only an `equal?` one.

**Names do not clash** (`syntax-rules` is hygienic): `tmp` above is a new variable at each
use, so `(swap! tmp y)` is right, and a `list` in a template is the macro's, also where
the caller has a variable `list`. A `define` in a template at the top level makes the
plain global name. The names of the special forms are the exception: they are never
hidden, neither by a variable nor in a macro.

`define-macro` renames nothing: take a `(gensym)` for a variable of its own.

    (define-macro (my-swap a b)
      (let ((t (gensym)))
        `(let ((,t ,a)) (set! ,a ,b) (set! ,b ,t))))

**How.** The macro (an object of type 6) is the value of its name; the name's `SYM-FORM`
is `F-MACRO`, so EVAL comes to it as to a special form, with no cost for the others. A
later `define` or a local variable of the same name hides the macro. Each name a
template brings in becomes an **alias**, a new symbol that knows the old one and the
macro's environment: bound (by a `let` of the template) it is a variable of its own;
not bound, it means the old name where the macro was defined (`ORIGIN`). In quoted parts
the names are plain.

**A use is expanded once.** The expansion is written over the form in the program (`F-MACRO`),
so a macro in a loop costs only at the first round: 10,000 rounds of the `while` above
take 1.33 s, of the same loop written out 1.31 s. A macro that is defined again changes only
the uses that have not run yet: define the functions that use it again, too. `eval`
works on a copy, so its list stays as it was, and expands each time.

Errors: "no syntax rule fits: (swap! 1)", "bad syntax rule", "no variable for ...",
"misplaced ...", "not a macro", "a special form's name" (a local macro cannot take one, a
global one can).

## Numbers

    scheme> (define (fact n) (if (= n 0) 1 (* n (fact (- n 1)))))
    fact
    scheme> (fact 30)
    265252859812191058636308480000000
    scheme> (/ 1 3)
    0.333333333
    scheme> (* 4 (atan 1))
    3.14159265

There are two kinds, and they mix:

| | |
|---|---|
| integers | exact, of any size up to 32768 bits (9864 digits). From -2^29 to 2^29 - 1 they are fixnums, as fast as before; a result that does not fit becomes a large integer, and one that fits a fixnum again |
| decimal numbers | a point or an exponent; 32 bits, 9.6 digits, of which 9 are shown; from about 1e-308 to 1e308 |

- An operation with a decimal number gives a decimal number: `(+ 1 0.5)` 1.5, `(* 2
  0.5)` 1.0. Only `min` and `max` give the argument as it is. There are no fractions:
  `(/ 1 3)` is a decimal number.
- `=` compares the values, `(= 2 2.0)` is #t; `eqv?` and `equal?` also the kind, #f.
  `memv`, `assv`, `case` and the hash tables find both kinds by their value; `eq?` does not.
- 0.1 has no exact form in base 2: 1000 times `(+ s 0.001)` gives 0.999999976. Money
  is better counted in cents.
- Too large is an error, "number too big", too small is 0.0. There is no infinity, no
  "not a number": `(/ 5 0)`, `(/ 5 0.0)` "division by zero", `(sqrt -1)` "no real square
  root", `(log 0)` "no real logarithm".
- The functions are right to about the 9 digits; `exp` and `expt` with a decimal
  exponent lose up to three of them for very large or small results, `sin` for angles
  of many turns.

**In compiled code** `+` and `-` are TADD and TSUB, whose V flag tells that an operand
is no fixnum or the sum does not fit; only then `N+`, `N-` are called. A comparison
checks the tags and goes on with `CMP2` or `ORD`. So programs with small integers run as
before; the first operand of `+` now waits on the Lisp stack when the second one can
allocate, which any arithmetic can.

Measured on the board:

| | |
|---|---|
| `(fib 24)`, fixnums | 320 ms (308 before there were other numbers) |
| `+` / `*` / `/` of two decimal numbers | 34 / 27 / 47 us |
| `sqrt` / `sin exp log atan` | 0.04 / about 0.2 ms |
| `(fact 100)` / `(fact 1000)`, 2568 digits | 5 / 336 ms |
| `number->string` of `(fact 1000)` / of a decimal number | 173 / 0.3 ms |

## The hardware

What the CPU gives LISP (`../cpu/isa.md`, LISP; `../cpu/cpu.md`):

| what | opcodes, registers |
|---|---|
| lists | `CAR` 0x2C, `CDR` 0x2D (no tag check), `RPLACA` 0x2E, `RPLACD` 0x2F |
| allocation | `CONS` 0x31: a cell at **L**, L + 8; when L > **HLIM**, exception 4 at the CONS, which runs again after the handler's RET |
| fixnum arithmetic | `TADD` 0x32, `TSUB` 0x33: ADD / SUB, V also when a tag is not 00 |
| tag tests | `TTAG mask, value` 0x87: Z = ((T & mask) == value) |
| tagging | `LSLI 2` / `ASRI 2` (0x47) |
| the Lisp stack | **LSP**, **LSPL**, **LSPH**; `LPUSH` 0x34, `LPOP` 0x35; exceptions 12, 13 |

The registers (MOVR selectors, `MOVR T, <reg>` = `4C 40+sel`, `MOVR <reg>, T` =
`4C sel`):

| register | selector | what |
|---|---|---|
| L | 0x23 | the allocation pointer: the next cell's address + 1 (tagged as a pair) |
| HLIM | 0x2B | the heap limit: the largest L at which CONS allocates (reset: 0, so CONS traps) |
| LSP | 0x2D | the Lisp stack pointer (in `stackregs`, next to PSP, RSP, FP) |
| LSPL | 0x2E | the lowest LSP may take, bit 0 = the check on (reset: off) |
| LSPH | 0x2F | the highest LSP may take, bit 0 = the check on (reset: off) |

LSP and its limits are there once: the interrupts do not use the Lisp stack, so they
are not swapped with the I flag as PSP and RSP are.

The exceptions (vectors at VEC + 4n; the FORTH kernel's handlers):

| n | what | the kernel |
|---|---|---|
| 4 | CONS: the heap is full (L > HLIM) | `THROW -257`; the Scheme writes vector 4 as a `JMPL GC-TRAP` |
| 12 | LPUSH below LSPL: the Lisp stack is full | `THROW -276` "Lisp stack overflow" |
| 13 | LPOP above LSPH: the Lisp stack is empty | `THROW -277` "Lisp stack underflow" |

Every exception comes back to the instruction that raised it, with nothing done: R =
its address, so a RET from the handler runs it again (that is how the GC works).

## Values

One 32-bit word, the low 2 bits its tag:

| tag | what | the word |
|---|---|---|
| 00 | fixnum | n * 4, n from -2^29 to 2^29 - 1 |
| 01 | pair | the address of an 8-byte cell + 1: the car at -1, the cdr at +3 |
| 10 | object | the address of its header word + 2 |
| 11 | immediate | the low byte says which |

The immediates:

| value | what |
|---|---|
| `$03` | `()`, the empty list (NIL) |
| `$07` | `#f` |
| `$0F` | `#t` |
| `$13` | unspecified (the value of a form that has none) |
| `$17` | the end of file |
| `$1B` | unbound (a symbol's value before `define`) |
| c * 256 + `$0B` | the character c |
| `$1F` | (never a value) the low byte of an object's header word |
| `$23` | (never a value) FWD: a cell or object the GC has copied |
| `$27`, `$2B` | (never a value) the reader's markers for `)` and a lone `.` |

An **object** is a header word, then its payload, padded to the next 8 bytes (at
least 8 in all):

    bits 31..13   the payload's length in bytes (up to 512 KB)
    bits 12..8    the type
    bits  7..0    $1F

| type | what | payload |
|---|---|---|
| 1 | symbol | its name (a string), its global value, the xt of its special form's word (0: none); an alias (from a macro's template) has two more: the symbol it stands for, the macro's environment |
| 2 | vector | values |
| 3 | closure | its parameters, its body, its environment |
| 4 | primitive | the word's xt (16-aligned: it looks like a fixnum to the GC), the least and most arguments (-1: any), its name |
| 5 | error object | its message, the list of its irritants |
| 6 | macro | its rules, ellipsis, literals, environment; or a procedure (`define-macro`) and three `()` |
| 7 | compiled procedure | its code's address in the dictionary (16-aligned), the values it captured |
| 8 | task | its user area (0: ended), its state, the thunk or the value, joined |
| 9 | several values | the values |
| 10 | hash table | the vector of its buckets, the number of keys, 4: `eq?`, the number of the GC its hashes are from, 4: there are hashes of addresses |
| 11 | port | 0 reads, 4 writes, 8 the screen and the keys; its string; how far it is read or written; its fileid (0: a string's port, 4: closed); the newlines in the pieces read before |
| 16 | string | bytes |
| 17 | large integer | its sign (0, -1), its magnitude in cells, the lowest first |
| 18 | decimal number | m (32 bits, the top one set), the exponent e, the sign: m * 2^e |

Below type 16 the payload is values, which the GC follows; from 16 up it is bytes.

## The heap and the garbage collector

Two **spaces**, the two halves of the **Lisp heap** (`LISP-HEAP @` .. `$770000`,
`memory.md`: the free memory is split into the FORTH heap and the Lisp heap), taken at
the LOAD (`HEAP-INIT`): 1 MiB each (`SPACE-SIZE`) with the kernel's split. For more,
the startup block moves the split before Scheme is loaded:

    HEX 370000 LISP-LIMIT! DECIMAL    // a 4 MB Lisp heap: two spaces of 2 MiB

One space is in use at a time. The FORTH heap (`ALLOCATE`) is not touched.

Pairs (CONS) and objects (ALLOC) are allocated together at L, 8-aligned, so a space
is one run of cells and objects: a word whose low byte is `$1F` starts an object,
anything else a cell.

- **CONS** allocates in hardware: the cell at L - 1, L + 8, in four pipeline steps.
  HLIM is the space's end - 7.
- **ALLOC** ( len type -- obj ) is FORTH: `ROOM` makes sure the bytes are there (a GC
  when not), then the header and 0s are written at L and L moves on.

When the space is full, **GC** copies what is alive into the other space (Cheney):
first the roots, then the copies are scanned from the start, and every pointer into
the old space is copied once (the old cell or object becomes FWD + where it went).
It needs no stack and no mark bits, it compacts, and its time grows with what is
alive, not with the garbage. Afterwards the other space is in use; when what is
alive leaves no room for what was asked: "out of memory".

**The trap.** At the LOAD, vector 4 (address `$10`) becomes `JMPL GC-TRAP`. A CONS
with a full space raises exception 4: R = the CONS's address, its car and cdr still
in S and T. GC-TRAP puts the two on the Lisp stack, collects, takes them back (moved)
and returns: the CONS runs again, with room.

### The roots

The GC moves what it keeps, so it must know every place a Lisp value is kept:

- the **LVARs**: variables made with `LVAR` (the symbol table, the symbols the reader
  needs, the error's value, ...), 64 at most
- the **Lisp stack** (`>L`, `L>`; 8192 cells): Scheme's stack for values that must
  live across an allocation
- the **constants of the compiled code** (`POOL`, block 5106)
- a trapped CONS's **two operands**

The FORTH stacks are **not** roots: they hold return addresses, loop indices and plain
numbers too, and the GC cannot tell them from values. So the rule for the code: **a
Lisp value on the FORTH stack is stale after anything that may allocate** (CONS,
ALLOC, INTERN, READ, ...) **or PAUSE** (EMIT, KEY, ...: another task may GC
meanwhile), except the two operands of that CONS. Such code keeps its
values on the Lisp stack (`>L ... L>`) or in LVARs. The reader, for instance, keeps a
list's items on the Lisp stack until the `)`, then builds the list with CONSes only.

**Texts in the heap.** The string primitives that make a string (block 5052) keep a
source's text as *base k n* (base the payload's start, k an offset, n a length) and
make the base good again after the one ALLOC. A GC changes in the old space only the
first two words of each object it copies (the header becomes `FWD`, the first payload
word the copy's address); an object it does not copy (dead) stays whole until the next
GC. So `FRESH ( base -- base' )`, right after the ALLOC: a base outside the old space
(`OTHER`) stays; with `FWD` at base - 4 it becomes the copy's payload; else it stays
(the old text is whole). Only a payload's start can be checked (an address inside a
text has no header before it), so k is added afterwards: `>TEXT ( base k n -- a n )`,
`MAKE-STRING3 ( base k n -- s )`. `string-append` puts base and length of each string
on the stack, adds the lengths, ALLOCs once, then copies each text after `FRESH`.
`MAKE-STRING ( a n -- str )` is for a text outside the heap (the reader, `INTERN`).

## The Lisp stack

The CPU's third stack, in memory like the other two, for the values the GC must
find: it holds nothing but Lisp values, so the GC can scan it, from LSP + 4 up to its
empty end.

It works as PSP: it grows down, a push stores at LSP and then takes 4 off it, a pop
adds 4 and then loads, so the top is at LSP + 4. For a stack in the words from A up
to B - 4:

    LSP  = B - 4            ; empty
    LSPH = (B - 4) | 1      ; an LPOP on the empty stack: exception 13
    LSPL = (A - 4) | 1      ; an LPUSH on the full stack: exception 12

| opcode | stack effect | what |
|---|---|---|
| `LPUSH` 0x34 | ( x -- )  L: ( -- x ) | the word at LSP = T, LSP - 4, then DROP |
| `LPOP` 0x35 | ( -- x )  L: ( x -- ) | DUP, then LSP + 4, T = the word at LSP |
| `LDR3 T, LSP, 4n` | | the n-th value from the top, without a pop |
| `ADDI2 LSP, 4n` | | drop n values (not checked) |

LPUSH and LPOP are two steps each (as ROT): nothing comes between them, and both
steps' stack ops are checked in the first, so a failing check stops the instruction
before anything is done.

In the Scheme, `L-STACK ( a n -- )` makes n cells at a the running task's Lisp stack:
it sets LSP, LSPL and LSPH, and `L0`, the stack's empty end, in the task's user area.
`LISP-STACK ( n -- )` takes the n cells, with 3408 bytes in front of them for the
reader's texts (`/RD`), from the FORTH heap (`ALLOCATE`) and keeps
their address in the user variable `'LSTACK`, so the stack goes back to the heap with
the task (`KILL`, `BUILD`) or when the task takes a new one (a second `LISP-STACK`).
OPERATOR's is 8192 cells (32 KB, `#LSTACK`) from the FORTH heap (`SCHEME-INIT`, at the
LOAD). The stack must never be in the Lisp heap: the GC would copy over it.
`L-EMPTY` empties the running task's stack (LSP = `L0` - 4); the REPL calls it before
each datum (and after an error), so a datum read halfway leaves nothing behind.
PAUSE keeps the three registers in the user area, so each task has its own stack
([Scheme in several tasks](#scheme-in-several-tasks)).

## The reader and the printer

The reader takes its lines from `'LREFILL` (the REPL: a prompt, then ACCEPT; later
the lines of source blocks). It reads:

| syntax | what |
|---|---|
| `(a b c)`, `(a . b)` | lists, dotted pairs |
| `'x` `` `x `` `,x` `,@x` | `(quote x)`, `(quasiquote x)`, `(unquote x)`, `(unquote-splicing x)` |
| `123`, `-45`, `+6` | integers of any size (a word has up to 256 characters) |
| `3.14`, `-.5`, `5.`, `1e-3`, `2.5e10` | decimal numbers: a point or an exponent |
| `"text"` | strings, with `\" \\ \n \t`; a string may go on over several lines (up to 1024 bytes) |
| `#xFF` `#b101` `#o17` `#d10` | integers in base 16, 2, 8, 10, also with a sign |
| `#\a #\A #\( #\space #\newline #\tab #\return #\escape #\delete #\backspace #\alarm #\null #\x41` | characters (the case is kept) |
| `#t #true #f #false` | the booleans |
| `#(a b c)` | vectors |
| `; ...` | a comment to the end of the line |
| `#\| ... \|#` | a comment, over lines too; they nest |
| `#;x` | the datum x left out |
| anything else | a symbol, in lower case |

The printer has two ways, as Scheme's `write` and `display`: `WRITE` shows strings and
characters as the reader reads them back (`"a\"b"`, `#\space`), `DISPLAY` as they are.
`(quote x)` comes out as `'x` (and `` ` `` `,` `,@` likewise), vectors as `#(...)`,
closures as `#<procedure>`, primitives as `#<primitive car>`, the immediates as `()`, `#t`, `#f`,
`#<unspecified>`, `#<eof>`, `#<unbound>`.

## Eval

`EVAL ( x env -- v )`: x and env go on the Lisp stack (the slots `L@ L2@`), then a
loop: a symbol is looked up, a pair whose car names a special form runs that form's
word, any other pair is an application, anything else is its own value.

An **environment** is `()` (the global one: each symbol's value cell) or a list of
**frames**, the innermost first; a frame is a pair whose car is a list of bindings
`(symbol . value)`. A closure's call makes one frame (`BIND`), so does `let`; a
`define` inside a body adds a binding to the first frame.

**Tail calls.** A special form's word gives either a value or "go on": then it has
set the loop's x (and env) to the form in the tail position, and EVAL goes round the
loop again instead of calling itself. An application of a closure does the same with
the closure's body (`BIND`, then `TAIL-SEQ`: the body's forms but the last evaluated,
the last one in the loop). So only the calls that are not in a tail position (the
arguments, the tests of `if`, the forms of a body but the last) use the FORTH return
stack; nesting them some hundred deep is fine, deeper is "too deep".

**Applications.** The operator and the arguments are evaluated (`EVLIS`: the values
wait on the Lisp stack, then become a list); a primitive's word is called with the
list, `( args -- v )`, after its number has been checked; a closure gets its frame
and its body goes on in the loop.

**A new primitive:** a word `( args -- v )` in SCHEMEV, then `' word min max DEFPRIM
name` (max -1: any number of arguments) before `SCHEME-INIT`. If the word allocates,
it takes what it needs out of args first (CONS's operands are safe).

**A new special form:** a word `( -- v TRUE | FALSE )` with x and env on the Lisp
stack (`L@`, `L2@`), then `' word DEFFORM name` before `SCHEME-INIT`. `EVAL-SYMBOLS`
puts each word's xt into its name's symbol (`SYM-FORM`), so EVAL finds it with one
fetch, however many forms there are.

In this interpreter calls outside a tail position nest about 266 deep. It does what
the compiler (next) leaves to it.

## The compiler

What is typed at the REPL or read by `(load)` is compiled before it runs: each
`lambda` (and `define` of a procedure) becomes flo32 code, subroutine threaded as
FORTH's own words are, made with FORTH's compiler (`:NONAME`, `COMPILE,`, `IF`, ...).
There is nothing to switch on. Measured on the board, in milliseconds:

| | interpreted | compiled |
|---|---|---|
| 10,000 rounds of a `while` macro (named `let`, `set!`) | 1518 | 10 |
| 10,000 rounds of `do` | 877 | 11 |
| `(fib 16)`, 3193 calls | 588 | 6 |
| `(tak 12 8 4)` | 261 | 5 |
| 20 times the naive reverse of 30 items | 118 | 32 |
| a vector of 5000 squares filled | 1117 | 34 |
| 100 times `(map (lambda (x) (* x x)) l)`, 30 items | 196 | 17 |
| `(fold + 0 l)`, 20,000 items | 205 | 41 |

A million rounds of the `while` take 954 ms (40 ticks a round), `(fib 24)` 320 ms.
Where the time goes into the library's words (`append`, `sort`), little changes.
Calls that are not in a tail position nest as deep as the return stack (3840 calls)
and the Lisp stack (8192 cells) allow: `(define (f n) (if (= n 0) 0 (+ 1 (f (- n
1)))))` uses 3 cells a call and gets 2700 deep, instead of 266.

**What is compiled.** A form that has a special form or a macro in it; a plain call,
`(fib 24)`, is interpreted: that is one step, then the procedure's code runs. A
top-level form that the compiler does not know is interpreted as a whole, and its
procedures are interpreted closures, slower but otherwise the same:

- forms with `define-syntax`, `let-syntax`, `define-macro` in them (macros in use are
  no problem: they are expanded first), a `define` at an odd place of a body
- a form with an error in its syntax, or in a macro's expansion: the interpreter then
  shows the error when it gets there
- all, with less than 32 KB left in the dictionary, and after `(compile-code #f)`

`(compiled? f)` tells. `eval` interprets its form, except a `define`. Compiled and
interpreted procedures call each other freely.

**What is different** from the interpreter:

- `+ - * quotient remainder modulo = < > <= >= zero? positive? negative? odd? even?`,
  `car cdr cons cadr cddr caar cdar caddr set-car! set-cdr! vector-ref vector-set!`,
  `eq? eqv? null? pair? not number?` are fixed when a procedure is compiled: one of
  your own with such a name must be defined **before** the procedures that use it. All
  other global names are looked up when the code runs, so they can be defined later or
  anew.
- The operands of one of these are worked out from the left to the right, as before,
  and all errors are the interpreter's; only the number of arguments is always "wrong
  number of arguments: #<procedure>".
- Tail calls among compiled procedures, and a loop, take no stack. A tail call from a
  compiled procedure to an interpreted one does: a loop that alternates between the
  two is a recursion.

**The loops of the library.** A call of `map` (one or two lists), `for-each`, `fold`,
`fold-left`, `fold-right`, `filter`, `any`, `every` or `vector-for-each` (one list, one
vector) in a compiled procedure becomes a loop in its code. A `(lambda ...)` written
there is no procedure any more, its body is in the loop; the name of a primitive
(`+`, `car`) is compiled in, too; any other procedure is called. 20,000 items each, in
milliseconds: `(fold (lambda (e a) (+ e a)) 0 l)` 40, `(for-each (lambda (x) (set! s (+ s
x))) l)` 33, `(filter (lambda (x) (> x 10)) l)` 86, `(every ...)` 50, `(any ...)` 46,
`(fold-right cons '() l)` 70, `(map + l l)` 87. These names are fixed when the
procedure is compiled, as `car` is: a `map` of your own must be defined before. At
the prompt, a plain `(fold + 0 l)` is interpreted and calls the primitive (205 ms).

The rules are macros, `syntax-rules` in the Scheme blocks 5174 and 5176, which the
Scheme reads when it is loaded: `(%inline! map 2 rules)` is for a call of the primitive
`map` with 2 arguments. The names in the rules mean the primitives, whatever a program
calls its variables. In them `(%op f)` stands for an argument that is the name of a
primitive.

**Where the code is.** In the FORTH dictionary, at HERE, as nameless words: it never
moves. The *procedure* is an object in the Lisp heap (type 7) with the code's address
and the values of the variables it captured: `(define (adder n) (lambda (x) (+ x
n)))` has one piece of code for the inner lambda, and each `(adder 5)` makes a new
object of 3 words. The GC frees the objects, not the code: the code of a procedure
that is defined again stays, some 100 .. 300 bytes each, until COLD. There is room
for 1.7 MB of it (`(forth "UNUSED")`). The code around the procedures (a loop typed
at the REPL) is given back after it ran. A definition takes some 3 ms to compile.

Constants in the code (symbols, lists, strings) move at each GC, so the code has the
address of a cell in the *pool*, chunks of the FORTH heap that the GC scans
(`SCAN-POOLS`, called through `'SCAN-MORE`).

### How it works

**A call.** The procedure and its arguments are pushed on the Lisp stack, the number
of arguments is on the FORTH stack: `CALLN ( n -- v )` jumps to a compiled
procedure's code; for a primitive or a closure it makes the list of the arguments and
does `APPLY-PROC`. The code checks n, finds its variables at `LSP + 4k`, drops them
all and returns the value in T. A tail call, `TAILN ( n d -- v )`, moves the new
arguments over the caller's d cells and jumps.

    (define (add1 n) (+ n 1))       DUP 1 <> IF BAD-ARGC THEN DROP
                                    LDR3 T, LSP, 0      n
                                    1 (a literal)       DUP, MOVI
                                    TADD, a branch on V to the error
                                    ADDI2 LSP, 8  RET

**Variables** are resolved while compiling: a slot of the Lisp stack, a cell of the
procedure's object (captured), or a symbol's value cell (global: two fetches; checked
only when it had no value yet). A variable that is captured **and** assigned is in a
box, a pair that all share.

**Loops.** A named `let` or a `do` whose name is only called in its own tail position
is no procedure: its variables are slots, the call stores them and branches back.
Used in any other way it is compiled as a procedure.

**The GC.** A value stays on the FORTH stack only while nothing can allocate
(`SAFE?`); else it waits on the Lisp stack. So `(+ (f 1) x)` keeps its values in
registers and `(+ x (f 1))` pushes x.

**Two steps.** The analysis (blocks 5108 .. 5120) expands the macros, rewrites
`cond`, `case`, `do`, `let*`, `guard`, `quasiquote` as simpler forms and makes a tree
of 14 kinds of nodes, with the variables resolved. The code (5122 .. 5130) is made
from the tree, the inner procedures first; heap room for this step is reserved before
it, so that no GC moves the tree. Whatever goes wrong is a THROW: `TRY-COMPILE` puts
HERE and the pool back, and the form is interpreted.

**A primitive with code of its own:** a word `( args -- )` that compiles it, args the
nodes of the arguments (`GEN2` compiles two of them, `,CK2` checks that both are
fixnums, else calls `CMP2`), then `' P-NAME n flags ' word DEFINL` (block 5124; flags 1: allocates
nothing, 2: leaves a FORTH flag).

## Saving your work

    scheme> (define (sq x) (* x x))       ; the square
    sq
    scheme> (save 6100)
    saved in block 6100

and after a `COLD` or a reset:

    scheme> (load 6100)
    scheme> (sq 5)
    25

The Scheme keeps the text of each definition typed at the prompt: `define`,
`define-syntax`, `define-macro`, `define-values`, and a `(begin ...)` that starts with
one of these. It is the text as it was typed, with its comments: those before it since
the last form, and one behind it on its last line. A name defined again takes the
place of its old text.

| | |
|---|---|
| `(save u)` | all kept definitions as Scheme text into block u and, as needed, u + 2, u + 4 ... |
| `(save u 'name ...)` | only these, in this order |
| `(load u)` | reads them back; they are kept again, so change some and `(save u)` again |
| `(definitions)` | the names, in the order they were first defined |
| `(definition 'name)` | the text, a string |
| `(forget-definition 'name)` | not saved any more; the name stays defined |

**What it writes over.** `save` writes only into empty blocks (all bytes 0, or all
$FF) and into those of an earlier `save`, else "save: the block is in use". Into a block
of an earlier `save` only when this session loaded or saved it, else "save: (load it)
first, it has other definitions": so a save after a reset cannot wipe out the one from
before. After that it replaces all that was there: `(save u 'name)` leaves only that
name in u; the blocks a longer save had before are made empty. u is an even number:
the odd ones are for shadow blocks. `save` does not know the directories: a file may
have blocks that are still empty, so take a u that no file has. Ctrl-C waits until
all is written.

### Changing a definition

`(edit 'sq)` opens the kept text of `sq` in the block editor (its keys: `README.md`, EDIT).
**F2** writes the text, **F12** leaves; then what was written is evaluated, and the new
text is the one that is kept. Without an F2 it says "not changed", and nothing happens.

| | |
|---|---|
| `(edit 'name ...)` | one or more definitions |
| `(edit)` | the last text again, with an error still in it for instance |

An error in the text is shown with its block and line, as at a `load` ("at the end of the
text": a `)` is missing); the definitions before it are done, and `(edit)` opens it again.
More definitions can be written into the text. A new `(edit 'name)` overwrites the last
text. It is in the blocks from 64 before the card's end on, which `save` does not take:
the change is on the card for good only after the next `(save u)`. Names without a kept text
(primitives, what was loaded from other blocks) are "no definition kept".

**What is not saved:** values. `(define n 5)` is saved as this text, also after a
`(set! n 6)`; a definition made by a running program (`eval`, a `define` in a
`(let ...)`) has no text; and what is loaded from other blocks is not kept, it is on
the card already. The order is the one of the first definitions: with a name that is
used at once, `(define b (+ a 1))`, a was defined before.

The blocks are Scheme source blocks like any other, the first of type 2 (application),
the others 1 (part): `LIST`, `EDIT` and `APPS` work, and `u SCM-LOAD` from FORTH. What
marks them as written by `save` is bit 3 of the header's byte 58. The title is
`Scheme: saved definitions`; give the first block another one in the editor, and the
next `save` there keeps it, for all its blocks. (The first saves had no flag: they are
known by that title, and get the flag when saved again.)

A line has 72 characters: a longer one is
cut at a blank or before a `(`, a string with a `\` at the line's end, a comment goes on
with a new `;`. (To the reader a `\` at the end of a line in a string joins the next
line, without the blanks at its start.) A single name of more than 72 characters is
an error: "save: a word too long for a line".

## Scheme source blocks

Scheme programs live on the card as source blocks, the same as FORTH's: the magic,
a title, `next` (the chain), a shadow block, the CRC, the last change; `LIST`, `EDIT`,
`INDEX`, `APPS` and `RECEIVE` work on them as they are. The **format** byte (57) says
the language of the text:

| format | language | LOAD | Scheme's `(load u)` | extension |
|---|---|---|---|---|
| 0 | FORTH | interprets it | "not a Scheme block" | `.fb` |
| 1 | Scheme | refuses it: -278 | reads it | `.scm` |

`(load u)` reads block u's 56 lines (the blanks at their ends cut), then the block it
`CHAIN`s to, and so on to a `next` of 0; each datum is evaluated in the global
environment. The input it came from is kept: a `(load 6000)` typed in a line goes on
with the rest of that line afterwards, and a `(load)` in a loaded block with the rest
of its block (4 deep). An error says where it was (`in block 6002 line 7`), then the
REPL shows it as always. From FORTH, `u SCM-LOAD` does the same (with the Scheme
loaded first), `SCM-FILE` ( a n -- ) for a [file](#files), and FILE's `RUN path` uses them
for a `.scm` program (it loads the Scheme when it is not there).

**From the editor.** LEDIT's Ctrl-L in a Scheme block writes the block and loads its program
(`../gui/lcars/README.md`, Load), the Scheme first when it is not there. The new definitions take
the place of the old ones; an error has the cursor on it. What was defined is there in the
REPL afterwards. LEDIT uses these FORTH words:

- `SCM-TRY` ( u u2 -- n ) loads the program in the blocks u .. u2 - 2 again: n is 0 or what was
  thrown. A guard in its first block, `(if (not (defined? 'hello)) (load 6002))`, would skip
  the changed text. So each name asked for with `(defined? 'name)` and defined in the same
  blocks (`(define name` or `(define (name`) loses its value first.
- `SCM-ERROR` ( -- u p p2 a n ), before the message is shown: the block (0: not known), the place in its
  text where the datum at the top level begins, how far it was read, and the name of the variable
  it is about (n 0: none). `.SCM-ERROR` ( n -- ) shows the message.
- `SCM-CODE` ( -- a ): the compiled procedures are in the dictionary below a.

**Back to the PC.** `make fetch` puts Scheme blocks edited on the board into their `.scm` file
(`README.md`, Back from the board).

**Making them.** On the PC, a `.scm` file in the form `tools/blocks.py` knows
(`@block` / `@shadow` sections) gives Scheme blocks: the language comes from the
extension, or from `@block ... lang=scheme` in any file:

```
@block title="queens" type=app
; queens: 6000 is the app's block; its code from 6002 on
(if (not (defined? 'queens)) (load 6002))
(queens 8)
@shadow
the eight queens: (queens n) prints the solutions for an n x n board
@block title="queens: code" type=part
(define (queens n) ...)
```

    make blocks FB=source/queens.scm FIRST=6000 PORT=COM4     on the board: 6000 RECEIVE
    make update FB=source/queens.scm FIRST=6000 PORT=COM4     or this, nothing to type

On the board, `1 BLOCK-FORMAT!` makes block SCR a Scheme block (`u BLOCK-FORMAT@`
gives it); in the editor (`EDIT`), **F9** switches the block between FORTH and Scheme,
and the status line shows which it is (`app   scheme`); LCARS's editor `LEDIT` has the
same F9, and shows the language in its bottom bar (with the next block and the
type). `LIST` ends its header line
with `scheme` for a Scheme block. In a directory (`source/file.fb`) a Scheme program is kind 0 .. 2, format
1, `SCM`: `ADD-SOURCE` takes the format from the block, `RUN` SCM-LOADs it.

**Loading once.** As FORTH's apps, a Scheme app's block guards itself: `(defined?
'queens)` is true once its code is loaded, so the second time only `(queens 8)` runs.

## The words (SCHEMEV)

The Scheme's words are in the vocabulary SCHEMEV (`ALSO SCHEMEV` finds them); only
`SCHEME` is in FORTH. The opcodes are words of their own written with the kernel's
assembler, `CODE ... END-INLINE` (`assembler.md`): one or a few bytes in every word
that uses them, no call. So the Scheme needs a kernel with the assembler: block 5002
refuses an older one (`Scheme needs CODE: newer kernel`).

| block | words |
|---|---|
| 5002 primitives | each task's variables: `UVAR LBUF LLEN LPOS 'LREFILL EOF? #CTX SRC-BLK SRC-LINE GUARDS TSTATE OUT CAP CAP0 HND`; `INLINE ( n -- )` (the newest word's INL, `dictionary.md`; `LVAR` uses it); `CAR CDR CONS SET-CAR! SET-CDR!`; `HP@ HP!` (L, the allocation pointer); `HLIM@ HLIM!`; `TAG UNTAG`; the immediates `NIL #F #T UNSPEC EOF-OBJ UNBOUND`; `FIXNUM? PAIR? OBJ? PTR? CHAR? >CHAR CHAR> TRUTH` |
| 5004 objects, roots | `T-SYMBOL T-VECTOR T-STRING`; `HDR@ TYPE@ LEN@ PAYLOAD OBJ-BYTES TYPE? SYMBOL? STRING? VECTOR?`; `LVAR`; `ERROR ( a n -- ) ERROR-WITH ( x a n -- )`; the Lisp stack: `>L L> L@ LDROP LSP@ LSP! LSPL! LSPH! L-STACK L-EMPTY`, `LSTACK`; `ERR-A ERR-N ERR-OBJ` (USER) |
| 5006 heap, GC | `SPACE-SIZE`; `GC GC-TRAP ROOM ALLOC ( len type -- obj ) HEAP-INIT HOOK-GC`; `#GC` |
| 5008 strings, symbols | `MAKE-STRING STR S=`; `LENGTH LIST>VECTOR`; `MAKE-SYMBOL SYM-NAME SYM-VALUE SYM-FORM INTERN ( a n -- sym ) FIND-SYMBOL`; `OBARRAY`; `S-QUOTE S-QUASI S-UNQUOTE S-SPLICE` |
| 5010 reader input | `PEEKC NEXTC UNREAD BLANKS SKIP FLUSH-LINE JOIN 'CAPTURE`; `READ-TOKEN 'NUMBER ATOM` |
| 5012 reader | `READ ( -- x )`, `READ-ITEM READ-LIST READ-QUOTED READ-STRING READ-CHAR READ-HASH` |
| 5014 environments | `L2@ L3@ L4@ L1! L2! L3! LPICK`; `T-CLOSURE T-PRIM CLOSURE? PRIM? MAKE-CLOSURE CLO-PARAMS CLO-BODY CLO-ENV`; `EVAL ( x env -- v )`; `LOOKUP ALIAS? UNALIAS ORIGIN VAR-VALUE VAR-SET DEFINE-VAR` |
| 5016 apply | `TAIL-SEQ EVAL-SEQ EVLIS BIND ARGC-OK? APPLY-PRIM SPREAD COMPILED? APPLY-PROC` |
| 5018 special forms | `F-QUOTE F-IF F-DEFINE F-SET F-LAMBDA F-BEGIN F-LET F-COND F-AND F-OR`; `LET-FRAME INIT-OF`; the names `S-ELSE S-ARROW` |
| 5020 quasiquote | `FORM? LIST2 APPEND2 QQ F-QUASI` |
| 5022 eval | `DEFFORM FORM-LINK` and the table of the special forms; `SPECIAL APPLICATION (EVAL) EVAL-SYMBOLS` |
| 5024 magnitudes | `M-R R# AA AN AS BA BN BS A@ B@ R! XCHG A<>B M-TRIM M-CMP M-ADD M-SUB M-MUL M-DIG`, in machine code `MAC MULC` |
| 5026 division | `M-S M-V M-Q M-DIV1 MULSUB ADDBACK QHAT SHL SHR M-DIV` |
| 5028 integers | `NUM? NUMX NUM FLO? INT MAG> OPS >INT U>INT S>INT U32 BIG+ BIG- BIG* BIGQ BIGR BIGM NSHL` |
| 5030 decimals | `FLO FLO> DSHL NORM >F F! F-MAG F-CMP F+ F- F* F/` |
| 5032 + - * / compare | `N+ N- N* NCMP NQUO NREM NMOD N/ NEXPT FSPLIT FLO>INT ORD CMP2 PARITY`, `(T+) (T-)` |
| 5034 reading | `DIGIT-OF T-DIGITS T-EXP BITS# RATIO>F DEC>F >NUMBER? ( a n base -- x -1 \| 0 )` |
| 5036 as text | `INT>TEXT SCALED DIGITS9 FLO>TEXT NUM>TEXT ( x radix -- a n )` |
| 5038 primitives 1 | `ARG1 ARG2 NFOLD P+ P- P* P-QUOTIENT P-REMAINDER P-MODULO COMPARE P= P< P> P<= P>= RAW BIGNUM? EQV EQUAL?` |
| 5040 primitives 2 | `P-CAR ... P-GC`, `CHECK-PROPER`, `DONE?`; `DEFPRIM PRIM-LINK` and the table of the primitives |
| 5042 primitives 3 | numbers: `FOLD FOLD1 NABS NMIN NMAX NGCD NLCM`, `P-ABS ... P-LCM` |
| 5044 primitives 4 | bits: `P-BIT-AND ... P-BIT-SET? BITS`; `PCNT CLZ ARSHIFT` are the kernel's |
| 5046 primitives 5 | lists: `CHECK-LIST LIST-REVERSE LIST-APPEND (APPEND) TAIL MEM ASS MAP1 EACH1`, `P-APPEND ... P-ASSOC` |
| 5048 primitives 6 | vectors, characters, strings: `CHECK-VEC CHECK-STR CHECK-INDEX`, `P-VECTOR? ... P-STRING-REF` |
| 5050 printer | `WRITE ( x -- ) DISPLAY ( x -- ) PRINT` |
| 5052 primitives 7 | `FRESH >TEXT MAKE-STRING3 COPY-STR SPAN APPEND-P`, `P-SUBSTRING P-STRING-APPEND P-SYMBOL->STRING P-STRING->SYMBOL P-NUMBER->STRING` |
| 5054 numbers: primitives | `ROUNDED R-FLOOR R-CEIL R-TRUNC R-NEAR ISQRT NISQRT`, `P-INTEGER? ... P-SQRT` |
| 5056 numbers: functions | fixed point, 60 bits behind the point: `FX* FX/N FX>F F>FX REDUCE SERIES ODDS EXPS`; `F-SIN` |
| 5058 numbers: functions 2 | `F-EXP F-LOG F-ATAN2`, `P-EXP ... P-EXPT` |
| 5060 load | `FMT-SCHEME ?CR SCHEME-BLOCK BLOCK-REFILL SAVE-SRC RESTORE-SRC LOAD-LOOP .WHERE SCM-BLOCKS P-LOAD P-DEFINED?` |
| 5062 special forms 2 | `ITEMS NEW-ENV F-NAMED-LET F-LET2 F-LET* F-LETREC F-CASE F-WHEN F-UNLESS` |
| 5064 do, cadr ... | `STEP-OF F-DO`; `CXR P-CAAR ... P-CDDDDR` |
| 5066 graphics, sprites | `INTS HW HW! HW? HW@`; `TEXT-COLOR RGB! LAYER-IN! GRAB? LOOK2 P-PATTERN!` and the table |
| 5068 sound, mouse, keys, time | `MASK>LIST P-HITS LIST3 P-TIME P-DATE RND SEED` and the table |
| 5070 input | `KEYED KEY-SYM HELD? KEY-CODE P-READ-CHAR P-READ-KEY P-KEY-DOWN? P-READ-LINE P-READ` |
| 5072 FORTH words | `>ARG >ARGS >WORD >FIX P-FORTH`; `FBUF`; `D-IN D-OUT` |
| 5074 catching errors | `T-ERROR ERROR? MAKE-ERROR RAISE ERR-TEXT ERR>VALUE THROUGH? F-GUARD P-WIND .ERR .RAISED` |
| 5076 raise, error, printer | `P-RAISE P-ERROR P-ERROR? P-ERR-MSG P-ERR-IRR (PRINT2)` |
| 5078 library, lists | `NEXT-ARGS FOLDL FILT`, `P-MAP P-FOR-EACH P-APPLY P-FOLD ... P-REMOVE` |
| 5080 library, lists 2 | `ANY1 OPTN`, `P-ANY ... P-LIST-SET!`; the table for both |
| 5082 library, sort, vectors | `MERGE MSORT RANGE VEC>LIST LISTS`, `P-SORT P-VECTOR-COPY ...` |
| 5084 library, chars, strings | `CHECK-CHAR NEIGHBOURS SCMP LOW? UP? UPPER DOWN` |
| 5086 library, strings | `LIST>STRING STR-MAP`, `P-MAKE-STRING ... P-S-CONTAINS` |
| 5088 # syntax | `BLOCK-COMMENT SKIP# BASE-OF #TOKEN` |
| 5090 character names | `#CHAR P-STRING->NUMBER` |
| 5092 macros, matching | `T-MACRO`, `ELL? MATCH-ELL MATCH-LEAF MATCH` |
| 5094 macros, templates | `COPY-CODE UNREV SHARES? ALIAS PLAIN? INST-NAME` |
| 5096 macros, expansion | `INST-ELL INST EXPAND EXPAND-HERE F-MACRO` |
| 5098 macros, the forms | `MAKE-MACRO F-RULES DEF-MACRO F-DEFSYN F-LETSYN F-DEFMAC` |
| 5100 macros, primitives | `P-GENSYM P-EXPAND (PRINT3) MACRO-INIT` |
| 5102 compiler: run time | `CALLN TAILN CALL-OTHER`, `PAIR-ERR ... VEC-ERR`, `@SYM VSLOT` (assembler) |
| 5104 compiler: code words | `L-WORD ,LW ,LREF ,LSET ,LDROP`, `,CAR ,CDR ,CK1 ,CK2 ,PAR ,ADD ,SUB` |
| 5106 compiler: constants, support | `POOL SCAN-POOLS ,K`, `REST-ARGS BOX MAKE-COMPILED G-CHECK S-SETA ...` |
| 5108 compiler: variables | the records, the scope: `C-NO REC NODE AN ADD-VAR SCOPE-FIND CROSS` |
| 5110 compiler: names, forms | `AN-VAR SET-NODE HEAD SCAN-DEFS BODY ARG-PRIM` |
| 5112 compiler: procedures, calls | `AN-LAMBDA AN-GOTO DEFINL AN-PRIM FIND-RULE OP-FORM AN-APP` |
| 5114 - 5120 compiler: the special forms | `C-IF ... C-NAMED C-LET`; `C-COND C-AND C-OR`; `C-DO C-CASE C-GUARD`; `C-QUASI C-FORMS (AN) BODY-SEQ` |
| 5122 compiler: code 1 | `GEN GEN-T ,RAW SAFE? GEN2 GEN-CMP` |
| 5124 compiler: primitives | `G-CAR ... G-CADDR`, the table of them |
| 5126 - 5128 compiler: code 2, 3 | `GEN-TEST G-IF ... G-LAMBDA`; `,BIND G-LET G-LOOP G-GOTO G-CALL T-CALL` |
| 5130 compiler: compile | `GENS GEN-LAM COMPILE-TOP` |
| 5132 compiler: top level | `ANY-FORM? TRY-COMPILE EVAL-TOP P-EVAL COMPILER-INIT` |
| 5134 tasks | `NEW-TASK TASK-RUN TASK-END START-TASK REAP C-FREE .TASK-ERR WARMED` |
| 5136 tasks, primitives | `P-SPAWN P-JOIN P-KILL P-TASKS ... P-EXIT`, `(PRINT4)` |
| 5138 values | `LIST>VALUES VALUES>LIST P-CALL-VALUES P-CHECKED`; `VAR-SPECS M-LET-VALUES M-RECEIVE M-LET*-VALUES M-DEFINE-VALUES` |
| 5140 call/cc, tables | `K-JUMP P-CALL/CC`; `DEFEXP` (a built-in macro), `MAKE-PRIM INIT-PRIMS INIT-EXPS` |
| 5142 hash tables | `KHASH SLOT CHAIN INTO SYNC FIND-KEY NEW-TABLE` |
| 5144 hash tables 2 | `GROW PUT KIND OR-ELSE UNLINK H-UPDATE`, `P-MAKE-HT ... P-HT-UPDATE/D` |
| 5146 hash tables 3 | `ENTRIES FILL-TABLE`, `P-HT-KEYS ... P-HT-COPY`; the table for the three |
| 5148 file ports | `IS-FILE? ?OPEN SPILL LEFT NLS MORE? TO-NL FILL-N FILL-NL` |
| 5150 string ports, output | `T-PORT MAKE-PORT S-EMIT OUT-TO PRINT-TO OUT-STR`, `P-DISPLAY ... P-CALL-OUT` |
| 5152 string ports, input | `PEEK-C READ-C TAKE PORT-REFILL READ-PORT` |
| 5154 ports, primitives | `P-OPEN-IN ... P-CUR-IN` and the table; `(PRINT5) PORT-INIT` |
| 5156 files | `FNAME ?FILE IN-FILE OUT-FILE CLOSE-PORT DROP-PORT WITH-PORT`, `P-CALL-IN P-CALL-FOUT P-WITH-FOUT P-CLOSE` |
| 5158 files 2 | `P-FLUSH P-EXISTS? P-DEL-FILE`; `FILE-LOOP .IN-FILE FILE-LOAD P-LOAD` (`load`) and the table |
| 5160 definitions | `CAPTURE-LINE CAP-ON DEF-KEY ADD-DEF TRIMMED COMMENT TOP-DATUM`, `P-DEFS P-DEF P-FORGET` |
| 5162 save, the lines | `WC LINE-END BREAK-LINE MARK NEXT-STATE` |
| 5164 save | `SAVED? LOADER EMPTY? CHECK-BLOCKS EDIT-BLK TITLE! SAVE-BLOCK WRITE-BLOCKS` |
| 5166 save, inline | `WRITE-TEXT SAVE-TEXT WRITE-DEF NAMED P-SAVE`; `PRIMS! P-INLINE P-NREV P-PROPER` (`%inline! %reverse! %list`) |
| 5168 edit | `VERSIONS EDITED P-EDIT` |
| 5170 a program anew | `UNGUARD`; in FORTH `SCM-TRY SCM-ERROR SCM-CODE`, for LEDIT's Ctrl-L |
| 5172 REPL | `REPL REPL-ONE .ERROR`; the tests `IOTA LSUM .HEAP GC-TEST`; `SCHEME-INIT`; `SCHEME`, `SCM-LOAD` and `SCM-FILE` (in FORTH) |
| 5174 - 5176 inline rules | Scheme text: the loops of [the library](#the-compiler), read by `SCHEME-INIT` |

Each source block has a shadow block (the odd one after it) that says what its words
do: `5003 LIST`, or `5002 EDIT` and its shadow there.

## Errors

A Scheme error is `THROW -300` (`SCHEME-ERROR`) with a message (`ERROR`) and maybe a
value (`ERROR-WITH`); the REPL catches every THROW, shows it and goes on with the
next line:

| what the REPL shows | from |
|---|---|
| `error: <message>` / `error: <message>: <value>` | a Scheme error: "unbound variable: foo", "not a procedure: 3", "wrong number of arguments", "not a number", "not a small integer", "not a pair", "number too big", "division by zero", "unexpected )", "out of memory", "not a Scheme block", "unexpected end of the input", ... |
| `error: <message> <value> ...` | `(error message x ...)` in a program, not caught |
| `error: uncaught: <value>` | `(raise x)`, not caught |
| `in block u line n` (before the error) | the error came from a `(load)`: where it was reading |
| `error: value stack full` / `empty` | exception 12 / 13 (`THROW -276` / `-277`): the Lisp stack; also compiled procedures nested too deep, some 2700 calls and more |
| `error: interrupted` | Ctrl-C (`THROW -28`): see [the break key](#the-break-key) |
| `error: too deep (the return stack)` | `THROW -5`: calls nested too deep, not in tail positions (or a list nested too deep for the printer) |
| `FORTH error <n>` | any other THROW |

### The break key

Ctrl-C stops a program that does not come back, `(let loop () (loop))` for one:
`error: interrupted`, and the prompt; what was defined is still there. It works as in
FORTH (`README.md`, The break key: after 250 ms, in the task that holds up the others,
else in the REPL), and in Scheme:

- `guard` does not catch it, so a loop around a `guard` stops too. The after of a
  `dynamic-wind` runs: sprites, sounds and the screen can be put back there.
- `read-char`, `read-key`, `read-line`, `read` and `flush-keys` that get a Ctrl-C end
  with it at once. At the prompt it drops a form that is not finished yet.
- It waits for a GC and for the compiler laying down code (`BREAK-OFF`), but not for a
  macro's procedure. A definition that was being compiled then is not made.

After a program that left graphics, sprites or sounds behind: `(forth "WARM")`. It ends at
FORTH's prompt with everything in order; `SCHEME` goes back, and all definitions are still
there. The tasks have ended as if killed (`WARMED`, block 5134).

### Catching errors

    (guard (e ((symbol? e) (list 'symbol e))
              ((error-object? e) (error-object-message e)))
      (car 3))                                       "not a pair"

`(guard (e clause ...) body ...)` gives the body's value. When an error ends the
body, e is bound to what was raised and the clauses are tried as `cond`'s (`=>` and
`else` too); with none that fits, the error is raised again, for the next guard
outside or the REPL.

| | |
|---|---|
| `(raise x)` | raises any value: e is x |
| `(error message x ...)` | raises an error object |
| `(with-exception-handler handler thunk)` | the thunk's value; what is raised meanwhile goes to `(handler x)` |
| `(raise-continuable x)` | as `raise`, but a handler may come back: its value is the value of `(raise-continuable x)` |
| `(error-object? e)` `(error-object-message e)` `(error-object-irritants e)` | the message, the list of the x |
| `(dynamic-wind before thunk after)` | the three called without arguments: after runs when thunk ends, also by an error (raised again then) or a [call/cc](#callcc): to put sprites, sounds or the screen back |

The Scheme's own errors are error objects too: `(car 3)` "not a pair" and `(3)`,
`nosuch` "unbound variable" and `(nosuch)`, "too deep (the return stack)", "out of
memory", "value stack full"; another THROW n of FORTH is "FORTH error" and `(n)`. An
error object prints as `#<error not a pair 3>`.

**A handler** is called where the `raise` is, before anything is left:

    (with-exception-handler
      (lambda (e) 10)
      (lambda () (+ 1 (raise-continuable 5))))       11

    (call/cc (lambda (k)
      (with-exception-handler
        (lambda (e) (k (list 'caught e)))
        (lambda () (raise 'boom)))))                 (caught boom)

While it runs, the handlers outside it are in force, so a `raise` in it goes to the
next one. After `raise` and `error` a handler must not come back (it leaves with a
`call/cc`, or raises something): else the error is "the handler came back" and x,
raised for the next handler outside. The Scheme's own errors, as in `(car 3)`, go to
the handler, too, but the thunk has been left then, with the after thunks of its
`dynamic-wind`s: a handler cannot repair a `(car 3)`. A `guard` inside the thunk comes
before the handler. Ctrl-C goes to no handler. Without a handler `raise-continuable`
is `raise`. Each task has its own handlers; a new task starts with none.

**How.** `guard` runs its body under FORTH's `CATCH`: its frame (the handler before,
PSP, T, S, the return address) is on the return stack, linked to the one before, so
guards nest as deep as the return stack (3840 cells for OPERATOR) allows, together
with the calls that are not in a tail position: more than 300 on the board; deeper is
"too deep", which the guards outside catch. CATCH does not keep the Lisp stack's
LSP: guard keeps it on the return stack too, and puts it back after a THROW. The
clauses run outside the CATCH, in the tail position: a loop that goes on from a clause
runs in constant space.

The handler in force is in a cell of the Lisp stack with the one outside it (`HND`, a
variable of the task, has the address). `with-exception-handler` CATCHes, too, for the
Scheme's own errors, so it nests as deep as guards do. A `(load)` inside a guard or a
handler's thunk does not print where its error was.

## Testing from FORTH

    (exit)              ; back in FORTH
    ALSO SCHEMEV
    500 GC-TEST         ; 500 rounds of 1000 cells of garbage, a list kept in KEEP:
                        ; the GCs, "all kept", then the heap
    .HEAP               ; the bytes used in the space, the GCs so far
    10 IOTA WRITE       ; (9 8 7 6 5 4 3 2 1 0)
    S" hello" INTERN WRITE
    PREVIOUS

`GC-TEST` runs the whole path: CONS traps, GC-TRAP with LPUSH / LPOP, the copy of
the roots, and the symbol table found again after it.

## The plan

| step | what | state |
|---|---|---|
| 1 | values and tags, the opcodes as words, the printer | done |
| 2 | symbols (the symbol table), the reader, a REPL that writes back what it read | done |
| 3 | the heap: two spaces, a copying GC (Cheney), its roots; the Lisp stack in the CPU | done |
| 4 | EVAL / APPLY: special forms (`quote if define set! lambda let begin cond and or`), closures, tail calls, primitives (`+ - * car cdr cons eq? ...`) | done |
| 5 | `guard`, `raise`, `dynamic-wind`, errors as Scheme values, named `let`, `let*`, `letrec`, `do`, `case`, `when`, `unless`, `=>`, `error`, `quasiquote`, `load` from source blocks | done |
| 6 | the library: lists, vectors, strings, characters, bits, the graphics, sound, mouse and input, FORTH words from Scheme, `sort`, `fold` ..., `eval` | done |
| - | macros: `define-syntax`, `let-syntax`, `syntax-rules`, `define-macro` | done |
| 7 | a compiler to flo32 code: subroutine threaded as FORTH, CAR / CDR / TADD inlined, `LDR3 T, LSP, 4n` for the arguments | done |
| - | the gaps in the language: hash tables, `values`, string ports, `call/cc` outwards | done |
| - | `save`: definitions kept as text and written into Scheme blocks; `with-exception-handler`, `raise-continuable`; the library's loops compiled in place | done |
| - | integers of any size, decimal numbers ([numbers](#numbers)); `edit`: a definition in the block editor | done |
| - | [files](#files): ports of the card's files, `(load "file")` | done |
| - | Scheme in several tasks (below), with FORTH's task words (`TASK`, `ACTIVATE`: `tasks.md`) | done |

## Scheme in several tasks

There is one Scheme for the machine, and several tasks can use it (FORTH's task
words, `tasks.md`):

**One heap for all tasks.** L and HLIM stay global, as they are: the tasks share the
heap and the global environment (the symbols' values), so what one task defines or
builds the others can use. Tasks switch only at PAUSE (cooperative), and a CONS with
its trap and the GC runs to its end within one task, so sharing L needs no lock. (Not
a heap per task: each would need its two spaces, and the tasks could share nothing.)

**A Lisp stack per task.** The user area has five cells for it (`memory.md`): LSP as
it was at the task's last PAUSE (`'LSP`), its LSPL and LSPH, and `L0`, the stack's
empty end (0: the task does not use Scheme), and `'LSTACK`, the stack's memory when it
came from the FORTH heap (`LISP-STACK`). PAUSE saves LSP, LSPL and LSPH into the
user area of the task it leaves and loads those of the task it goes to; `L-STACK`
sets the registers and `L0`. A task that runs Scheme gives itself a stack first, from
the FORTH heap:

    TASK WORKER
    : WORK  WORKER ACTIVATE  1024 LISP-STACK  ... ;
    WORK  ...  WORKER KILL      // KILL FREEs the task's area and its Lisp stack

`ERR-A`, `ERR-N`, `ERR-OBJ` (the error the REPL shows) and `WRITE?` (the printer's
mode) are USER variables: each task has its own. From Scheme it is simpler:
[`spawn`](#tasks-from-scheme).

**The GC scans every task** (`SCAN-TASKS`). Its roots: the LVARs (global), and for
each task in the ring with `L0` not 0 the cells from its LSP + 4 up to its `L0` (the
running task's LSP from the register, the others' from `'LSP`), each task's
`ERR-OBJ`, and a trapped CONS's operands (the running task's, on its Lisp stack).

**No lock: safe points.** The GC never PAUSEs (it does no I/O and waits for nothing),
so no other task runs while it copies; the only question is where the other tasks
stopped. A task stops only at PAUSE, so the rule of the roots grows by one word: a
Lisp value on the FORTH stack is stale after anything that may allocate **or PAUSE**.
Every PAUSE a Scheme task can reach is a safe point, with its Lisp values on its Lisp
stack:

| where Scheme can PAUSE | safe? |
|---|---|
| the reader (ACCEPT, KEY: a line, a key) | yes: a list's items wait on the Lisp stack |
| EVAL between two evaluations | yes: x, env and the values are on the Lisp stack |
| the printer (EMIT when the output waits) | yes: `.PAIR` keeps the rest of the list on the Lisp stack, `.VECTOR` the vector, `.RAW` / `.QUOTED` the string (one character at a time from the heap) |
| the REPL between EVAL and WRITE (`?CR`) | yes: the value waits on the Lisp stack |
| a primitive that does I/O (`display`, `load` reading blocks) | as the printer; `load` copies each line into LBUF, so it is safe |
| a primitive that waits (`sleep`, `note`, `read-key`, `forth`) | yes: its arguments are numbers by then, a string for `forth` is copied out of the heap |

A lock that makes a GC wait while another task is in an unsafe place was weighed and
left out: the waiting task would PAUSE inside a CONS's trap, with the CONS's operands
on its FORTH stack, and a second task collecting meanwhile would leave them stale;
and a task that allocates while it holds the lock never gets it back.

**Each task's own.** The reader's state (`LLEN LPOS 'LREFILL EOF? #CTX SRC-BLK SRC-LINE
GUARDS`) is in user variables (`UVAR`, block 5002: as `USER`, but inlined: 6 bytes,
the offset below 128). Its texts (the line, a string being read, the contexts of the
loads, the strings for `(forth ...)`; 3408 bytes, `/RD`) lie in front of the task's
Lisp stack and come and go with it. So two tasks can `(load)` at the same time.

**One at a time.**

- *The compiler* (`C-BUSY`: the task that uses it) never PAUSEs by itself, but a
  `define-macro` procedure that it calls may; the other tasks interpret meanwhile. A
  task has no dictionary (its `H` is 0), so all code goes to the end of OPERATOR's:
  `D-IN` / `D-OUT` (block 5072) take its `HERE` and give it back. While OPERATOR is
  inside a FORTH definition nothing is compiled. A `CREATE` typed in FORTH and its
  `ALLOT` belong on one line when a task may compile in between.
- *The input* (`KEY` wakes one waiting task only): `read-char read-key read-line read`
  and the REPL's prompt own FORTH's facility `KEYS` while they wait (`KEYED`). Who asked
  first gets the keys: a task that waits in `read-char` gets the next key typed, the
  REPL's line begins after it.

### Tasks from Scheme

    scheme> (define ticks 0)
    scheme> (define t (spawn (lambda ()
    ..   (let loop () (set! ticks (+ ticks 1)) (sleep 1000) (loop)))))
    scheme> ticks                                  ; the REPL goes on meanwhile
    5
    scheme> (kill t)
    scheme> (join (spawn (lambda () (fib 20))))    ; its value
    6765

| | |
|---|---|
| `(spawn thunk [cells])` | a new task that calls thunk (no arguments); its value is the task. cells: the size of its return stack and of its Lisp stack, 128 .. 8192 (1024) |
| `(yield)` | the other tasks' turn |
| `(join t)` | waits until t has ended: the value of its thunk; an error that ended it is raised again here; "the task was killed" |
| `(kill t)` | ends t where it is (no `dynamic-wind` of it runs); an ended one: nothing. Ctrl-C does not end a task that takes its turns |
| `(exit)` | in a task: ends it (in the REPL: back to FORTH, or to LCARS when the Scheme was started there; the tasks go on) |
| `(tasks)` | the list of those that run (not the REPL) |
| `(current-task)` | the running one, `#f` in the REPL |
| `(task? x)`, `(task-done? t)` | is x a task; has t ended |
| `(lock-screen)`, `(unlock-screen)` | FORTH's facility `SCREEN`: between them no other task that asks for it, too, can print: whole lines |

**The switch is cooperative**: a task runs until it prints, waits (`sleep`, `note`,
`frame-wait`, a key, `join`) or calls `yield`. So `(set! n (+ n 1))` needs no lock, but
a task that computes for a second stops the REPL and all others for a second, and one
that loops without any of these stops them for good: Ctrl-C ends it
([the break key](#the-break-key)), and the others go on.

**An error** that ends a task is shown at once, `error in a task: not a pair 5`, unless
someone waits in `join`: then it is raised there.

**What a task costs**: 15 KB of the FORTH heap with 1024 cells (its area 7.6 KB, the Lisp
stack and the reader's texts 7.4 KB); 49 with 8192 cells each fitted in, then "no room
for a task". With 1024 cells `(define (deep k) (if (= k 0) 0 (+ 1 (deep (- k 1)))))` gets
340 calls deep compiled, 168 interpreted. A task
cannot free its own memory: `REAP` does (the REPL before each datum, `spawn`). Making
one, running it and joining it takes 2 ms, a switch some microseconds.

**How** (blocks 5134, 5136). `NEW-TASK` makes a FORTH task as `TERMINAL` does, but with no
name in the dictionary (`.TASKS` shows `SCM-TASK`). The Scheme object (type 8: the task's
UP or 0, its state, the thunk and later the value, whether someone joins it) is the first
cell of the task's Lisp stack, so the GC keeps it. `TASK-RUN` calls the thunk under
`CATCH`, `TASK-END` puts the result into the object and stops.

## Notes

- `COLD` throws away the Scheme's words, but vector 4 still jumps to where GC-TRAP
  was. Nothing else uses CONS, so that does not matter until Scheme is loaded again
  (which writes the vector again).
- `LISP-LIMIT!` refuses to move the Lisp heap once the Scheme is loaded (-274: the Lisp
  heap is in use). `DICT-LIMIT!` does not touch the Lisp heap: it only needs the FORTH
  heap empty.
- One heap and one reader for the machine; a Lisp stack per task (see [Scheme in
  several tasks](#scheme-in-several-tasks)).
- The Scheme's blocks are text for the editor: `5002 EDIT`. They are sent from the PC
  as `source/scheme.fb` (`tools/blocks.py`: `@block` / `@shadow` sections).
