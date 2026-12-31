# The dictionary of the flo32 FORTH machine

The code is **subroutine threaded, with inlining**: a word's code is flo32 code, a
colon definition calls other words with `JSRS` / `JSR` / `JSRL` and ends with `RET`,
and short words (the primitives) are copied into the caller instead of called.

**Every word's code starts at a 16-byte boundary**, the start of a cache line and of
fetch's instruction buffer. A call to a word fetches exactly the line its code starts
in, and a word of up to 15 bytes plus `RET` is one line. The dictionary is built
around that boundary.

The memory around it is in `memory.md`, the numbers in `memmap.inc`.

## A word

The header is right in front of the code: the name, then one cell, the **header
cell**, which ends exactly at the boundary where the code begins. Padding goes in
front of the name.

    ... code of the word before ... RET | pad | name | header cell | code ... RET | pad | ...
                                                                    ^
                                                                    xt: 16-byte boundary

    xt - 4         the header cell
    xt - 4 - len   the name (len bytes, in order)
    xt             the code
    xt + 16        the body of a CREATE'd word (its data)

So everything is a fixed offset from the xt: there is no code field and no pointer
from the header to the code.

| from | to | how |
|---|---|---|
| xt | header cell | `xt - 4` |
| xt | name | `xt - 4 - len` (len from the header cell) |
| xt | body | `xt + 16` (`>BODY`, a CREATE'd word) |
| header cell | next older word of its thread | its LINK field |
| a word list | the newest word of thread t | the word list's cell t holds an xt |

The padding is at most 15 bytes a word: `:` puts HERE so that `HERE + len + 4` is a
multiple of 16.

## The header cell

One 32-bit cell holds everything but the name:

    bits 31..27  LEN    the name's length, 0 .. 31 (FORTH 2012 needs 31)
    bits 26..23  INL    0: a call; 1 .. 15: inline this many bytes of the code
    bits 22..4   LINK   the xt of the next older word in its thread, bits 22..4 (0: the end)
    bits  3..0   FLAGS  bit 0 IMMEDIATE    runs while compiling
                        bit 1 COMPILE-ONLY  only while compiling (IF, ;, ...)
                        bit 2 HIDDEN        not found: while it is being defined
                        bit 3 CREATED       has a body at xt + 16 (CREATE, VARIABLE,
                                            DOES>): >BODY checks it

LINK can drop bits 3..0 because every xt has them 0, and bits 31..23 because the
SDRAM is 8 MB: an xt is below `$80_0000`. So `LINK = cell & $7F_FFF0`, and the four
flags sit in the bits the alignment frees.

All fields add up without overlapping, so the assembler writes a header cell as a sum
(a relocatable symbol plus constants):

    .word  prev_xt + (len << 27) + (inl << 23) + flags

## Finding a word

A word list is 32 cells, one for each **thread**: the xt of the thread's newest word (0:
none). A name is always in the same thread, so only that one is searched:

    thread = (length + first character + last character) mod 32

Capitals and small letters are 32 apart, so they give the same thread. The sum spreads the
names as evenly as one over all their characters would (FORTH's 372 words: 3 .. 19 a
thread). `FIND` walks LINK from the thread's cell:

    xt = the word list's cell of the name's thread
    while xt != 0:
        h = mem[xt - 4]
        if (h >> 27) == len and not HIDDEN and the len bytes at xt - 4 - len match:
            found: xt, IMMEDIATE from h
        xt = h & $7F_FFF0

The length is in the same cell as the link, so a word with the wrong length costs
one load and a compare. Names are kept in capitals and compared without case: `dup` and
`DUP` are the same word.

The search order (`CONTEXT`, `#ORDER`) and `CURRENT` are in the user area; FORTH
2012's word lists (`WORDLIST`, `SET-ORDER`, `VOCABULARY`, ...) are in `wordlists.fs`. A
`WORDLIST` is 32 cells at HERE; a `VOCABULARY`'s body is its word list's 32 cells, then a
link to the vocabulary before (`VOC-LINK`), then its name (for `ORDER`). The kernel's
words and those of `wordlists.fs` and `editor.fs` are in FORTH, the words that use the hardware (the screen, the
SD card, the fonts, the frames and the clock, the device addresses) in COMPUTER, the
editor's own words in EDITOR, the system's variables in SYSTEM, and the search order's
own words (`FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER WORDS FORTH-WORDLIST ...`) in
ROOT. The search order after COLD (and `ONLY`) is FORTH COMPUTER; `(FIND)` always
searches ROOT after the search order, so those words are found whatever it is (and
`SEARCH-WORDLIST` uses `(SEARCH)`, one word list without ROOT). In `forth.s` a line `; @chain SYSTEM` (or
`; @chain COMPUTER`, `; @chain ROOT`) puts the headers after it into a word list of their own (each links
to the word before it in its thread, the first to 0) until `; @chain FORTH`; a word list
may be taken up again further on. The table `wl_init` at the end of `forth.s` holds the
newest word of every thread, and COLD copies it into the four word lists (`WL_FORTH` ..
`WL_ROOT`, `memmap.inc`). `tools/heads.py` checks every thread and the table.

Until 2026-12-27 a word list was a single thread. A number was looked for in all 676 words
of FORTH, COMPUTER and ROOT before it was taken as a number, `DUP`, one of the oldest
words, in 398, and the headers did not fit into the cache. First it got 8 threads, the same
day 32 (a found word of FORTH takes about 7 headers instead of 25, a number about 18
instead of 82; 64 would bring little more, and the hash is not as even there). Measured
on the board (42 MHz), in ticks per search; the last column compares 32 threads with 1:

| | 1 thread | 8 threads | 32 threads | |
|---|---:|---:|---:|---:|
| `+` | 8,218 | 763 | 340 | 24 x |
| `DUP` | 9,517 | 910 | 404 | 24 x |
| `SWAP` | 9,848 | 968 | 365 | 27 x |
| `DROP` | 9,861 | 912 | 344 | 29 x |
| `1` (a number, not found) | 17,055 | 1,387 | 510 | 33 x |
| a missing name of 30 characters | 16,600 | 1,173 | 392 | 42 x |
| the newest word | 376 | 142 | 133 | 2.8 x |
| `EVALUATE` of `1 2 + DROP DUP DROP SWAP SWAP` | 94,229 | 10,116 | 4,520 | 21 x |

The search loop became shorter too, and the headers of a search now fit into the cache.
Searching is still about 70 % of that `EVALUATE` (97 % with 1 thread). `WORDS` still lists
the newest word first: it takes the highest xt of all the threads each time.

## Where a word comes from

`' name SOURCE-OF .` ( xt -- u ) gives the source block a word was LOADed from, 0 for a word
of the kernel, of a text file typed in or INCLUDEd at the prompt, or typed. Nothing of it is in
the word's header: words lie in memory in the order they were compiled, so it is enough to know
where each block began. `LOAD` writes an entry (HERE, the block) into `SRC-LOG` (SYSTEM) when it
begins with a block, also with one it CHAINs to, and when a LOAD in a block is done and that
block goes on (`src_note` in `forth.s`; a second entry with the same HERE replaces the first).
SOURCE-OF looks from the last entry back for the first one not above the xt. The log has room for
1024 entries (FILE and all of LCARS: 111); when it is full, the words after it have no block. A
text file INCLUDEd in a block counts as that block.

LEDIT's Ctrl-D uses it (`../gui/lcars/README.md`).

**What is open.** `:` and `:NONAME` set two counters to 0 (`UNCLOSED`, in SYSTEM): the `IF` and
`WHILE` that wait for their `THEN`, and the `BEGIN`, `DO` and `FOR` that wait for their `UNTIL`,
`LOOP`, ... . `;` wants both 0 and no `DO` or `LEAVE` left on the LEAVE stack, else THROW -22
("THEN, LOOP, REPEAT or UNTIL is missing"); the word stays hidden, so an older one of the name is
still found. A `THEN`, `ELSE`, `LOOP`, ... with nothing open is THROW -286 at once, before it patches
a wrong place. So LEDIT's Ctrl-L has the cursor on the `;` or on the word that is too many. The stack
is not compared: a value may stay on it from before `:`. Not noticed: the right number of each, but
crossed (`BEGIN IF UNTIL THEN`; with `WHILE` such a thing can be right), a `CASE` without `OF`,
and the assembler's `IF, THEN,` (`END-CODE` checks the stack). A word that compiles several `AGAIN`s for
one `BEGIN` corrects the counter: Scheme's compiler does (`LOOP-IN`, `G-GOTO`).

**Forgetting.** `a (FORGET)` (SYSTEM) takes out everything compiled from address a on: in each word
list the threads are followed from the newest word to the first one below a, the
vocabularies and the entries of `SRC-LOG` from a on go, the tasks named there are KILLed, HERE is a
again. A thread runs from new to old and an xt is never below an older one's, so nothing has to be
noted beforehand. It does not know who still uses these words (a list with their xts, an
interrupt): `(QUIET)` stops the sound, timer 1 and the sprites and resets 'KEY and 'EMIT, the rest is the
caller's. `LOAD-ERROR` ( -- u n ) gives the block the last LOAD failed in and `>IN` there
(after the `EVALUATE` or `INCLUDE`, when the error was in its text). LEDIT's Ctrl-L uses
all three.

## Compiling

### Calls

A word that is not inlined is called with the shortest call that reaches it:
`JSRS` (2 bytes, -128 .. 127), `JSR` (3 bytes, 32 KB), `JSRL` (4 bytes, 8 MB).

`;` compiles `RET`, or, when the last thing compiled is a call and nothing jumps to the
place after it, turns that call into a jump (a tail call): `JSRS` -> `JMPS`, `JSR` ->
`JMP`, `JSRL` -> `JMPL`. Each jump is its call's opcode + 1 (`$42` -> `$43`, `$82` ->
`$83`, `$C2` -> `$C3`) with the same offset, so `;` only sets bit 0 of the opcode byte;
the code does not change size, and the jump, like the call, is redirected in decode.
`EXIT` does the same (since 2026-12-17): `... IF foo EXIT THEN ...` jumps to `foo`
(and lays down no `RET`); otherwise it compiles `RET`. The kernel's `c_tail` does it for
both.

A tail call changes the return address the called word sees (its caller's caller),
as it always did for `;`: a word that reads or changes its own return address (`R>`
... `>R` tricks) must not be the last call before `;` or `EXIT`.

### Inlining

A word with INL = n > 0 is copied: the first n bytes of its code (all but its `RET`)
go into the caller. Such code must not depend on where it is: no calls, and no branch
out of the n bytes. The compiler copies it **instruction by instruction** (the length
is in bits 7..6 of each opcode byte) and keeps the line rule. A `SKIP` in the code and
the rest of its line are left out, and an instruction cut off by the end of its line in
the original gets its 0s back: the copy is padded or cut off where it needs it.

Examples (bytes of code, `RET` not counted):

| word | code | INL |
|---|---|---|
| `DUP` `DROP` `SWAP` `OVER` `+` `AND` ... | the opcode | 1 |
| `>R` | `PUSH DROP` | 2 |
| `R>` | `DUP POP` | 2 |
| `RDUP` `RDROP` | the opcode | 1 |
| `2DUP` | `OVER OVER` | 2 |
| `ABS` `PCNT` `CLZ` `RBIT` | the opcode (0x89, 3 bytes) | 3 |
| `MIN` `MAX` `UMIN` `UMAX` `LSHIFT` `RSHIFT` `ARSHIFT` `LROTATE` `RROTATE` | `MIN3 T, S, T` ... `ROR3 T, S, T`, `NIP` | 5 |
| `LOG2` | `CLZ INV ADDI2 T, 32` | 7 |
| `UM+` | `ADD DUP SETB CS` | 4 |
| `D+` `D-` | `MOVR r1, T DROP MOVR r0, T DROP`, `ADD2 S, r0 ADC2 T, r1` (`SUB2` `SBC2`) | 12 |
| `D<` `DU<` `D=` | as `D-` (`XOR2` for `D=`), then `NIP SET LT` / `LO` (`OR SET TZ`) | 15 |
| a `VARIABLE` | `DUP LIT24 addr` | 5 |
| a `CONSTANT` (fits 24 bits) | `DUP LIT24 n` | 5 |
| a `CONSTANT` (32 bits) | `DUP LIT24 low LITH high` | 7 |

So a variable or a constant compiles as its literal, with no call. `COMPILE,` sees
that (an inlined word that is only `DUP` and a `LIT`: a `VARIABLE`, a `CONSTANT`,
`TRUE`, `FALSE`, `BL`, ...) and compiles it as a literal (`c_lit`): the shortest `LIT`,
and the peephole below sees it.

**Short colon words** (2026-12-20). `;` sets INL itself (`c_short`) when the word's code is
at most `INLINE-MAX` bytes (a variable in SYSTEM: 15 at COLD, the most INL can hold; 0:
none) and can be copied (`c_plain`): no call, no jump (so no `IF`, no loop, no `EXIT`),
nothing on the return stack (`>R` `R>` `R@` `I` `J`: a copy has no return address of its
own there), no `PC` or `FP`. The table `t_inl` says which opcodes are allowed and which of
their bytes name a register.

    : SQ DUP * ;                    // DUP MUL NIP: INL 3
    : T6 0 1000 0 DO I SQ + LOOP DROP ;

`T6` has no call: it is the code of `I DUP * +`. A call of such a word costs about 9 ticks
(measured on the board 2026-12-20: `CALL`, `RET` and the two refetches), the copy none of
them. What to know:

- The word keeps its code and its `RET`: `'`, `EXECUTE`, `CATCH` work as before.
- A copy can fuse and cancel with its neighbours (below), and a word that is only a
  literal (`: FIVE 5 ;`) compiles as that literal.
- `0 INLINE-MAX !` (`ALSO SYSTEM` finds it) before a word keeps it a called one, e.g. to
  patch its code later: the copies do not change with it.
- Size: at 15 the games grow by 1 to 4 %, at 8 hardly at all, but their short words mostly
  hold an address and are 9 to 15 bytes. Calls that became copies (about, counted while compiling),
  with 8 / with 15: Scheme 725 / 807, `climb` 0 / 120, `firefly` 24 / 152, `swarm` 56 / 121,
  `lander` 25 / 62, `invaders` 0 / 17.
- `:NONAME` words are always called.

A word of your own can be a primitive too: `CODE name ... END-INLINE` (the assembler,
`assembler.md`) sets its INL; the code must then not depend on where it is: no calls
and no branches (not even `CJMPL` or `UNEXT`: their target is an offset in the line,
and a copy lands somewhere else in a line).

### The line rule

An instruction that runs over the end of its 16-byte line is cut off there: its missing
bytes read as 0, and the next instruction is at the start of the next line
(`../cpu/isa.md`, the line rule).

Since 2026-12-23 the compiler lays down every instruction the same way (`c_ins` in
`forth.s`), whichever it is: it is built in a 4-byte buffer (the register `r4`, the opcode in
bits 7..0, whose bits 7..6 give the length), and when it would cross the end of the line,
`c_fit` looks at its bytes past the end:

- all 0: they are left out, and `HERE` is the start of the next line;
- else a `SKIP` (`0x3C`) and 0s go up to the line's end first. Fetch goes on at the next
  line in 1 tick, however long the padding.

`c_op` puts an opcode byte (`r3`) in front of the operand bytes (`r4`) and goes on in
`c_ins`. Only a branch or a call asks for room for all its bytes first (`c_room`): its offset
counts from the next instruction, so it depends on where the instruction is. That costs
nothing: a branch back never ends in a 0, and one forward goes nowhere yet when it is
laid down (`c_resolve` fills in its offset later).

**This kernel needs a bitstream of 2026-12-23 or later**: on an older one the
instruction after a cut-off one is looked for in the wrong place.

### Literals

| value | code |
|---|---|
| -128 .. 127 | `DUP LIT8 n` (3 bytes) |
| -32768 .. 32767 | `DUP LIT16 n` (4 bytes) |
| +-8 M | `DUP LIT24 n` (5 bytes) |
| the rest (32 bits) | `DUP LIT24 low LITH high` (7 bytes): LIT24 the low 24 bits, `LITH` the top byte (`../cpu/isa.md`) |

### The peephole

`COMPILE,` (so every word the interpreter compiles) first asks the peephole
(`c_peep` in `forth.s`). The compiler remembers the last literal it compiled (where its
`DUP` is, where it ends, its value: `PEEP`, `P_LIT...` in `memmap.inc`) and the last
comparison (`P_CMP...`). When the word after one of them is one the peephole knows,
and no branch goes to the place between them (`G_LABEL`), the literal is taken back
(`HERE` set back to its `DUP`) and the two become one instruction, with no `DUP` and
nothing popped:

| source | before | now |
|---|---|---|
| `1 +` `-1 +` `4 +` `-4 +` (and `n -` as `-n +`) | `DUP LIT8 n ADD` | `INC` `DEC` `INCW` `DECW` |
| `n +` (8 bits) | `DUP LIT8 n ADD` (4 bytes) | `ADDI2 T, n` (3 bytes) |
| `0 +` `0 -` | `DUP LIT8 0 ADD` | nothing |
| `n +` (wider) | `DUP LIT16 n ADD` | `MOV2 r13, T` `LIT16 n` `ADDR T, r13` |
| `n AND` (8 bits; `OR` `XOR` the same) | `DUP LIT8 n AND` | `MOVI2 r13, n` `ANDR T, r13` |
| `n AND` (wider) | `DUP LIT16 n AND` | `MOV2 r13, T` `LIT16 n` `ANDR T, r13` |
| `n LSHIFT` (0 .. 31; `RSHIFT` `ARSHIFT` `LROTATE` `RROTATE`) | `DUP LIT8 n LSL3 T, S, T NIP` (8 bytes) | `LSLI n` (`LSRI` `ASRI` `ROLI` `RORI`, 2 bytes) |
| `n *` (n = 2^k) | `DUP LIT8 n` and a call of `*` | `LSLI k` |
| `n =` (8 bits; `<>` `<` `>` `U<` `U>` the same) | `DUP LIT8 n CMP NIP SET EQ` | `CMPI2 T, n` `SET EQ` |

A comparison (`=` `<>` `<` `>` `U<` `U>`, with or without a literal, `0=` `0<>` `0<`)
right before `IF`, `WHILE` or `UNTIL` is taken back too, and the branch tests its
flags (the kernel's `c_cond`): no flag is made, and nothing is tested twice.

| source | before | now |
|---|---|---|
| `a b < IF` | `CMP NIP SET LT` `CMPI2 T, 0` `DROP` `CBRL EQ, >` | `CMP` `DROP` `DROP` `CBRL GE, >` |
| `x 5 = IF` | `DUP LIT8 5 CMP NIP SET EQ` `CMPI2 T, 0` `DROP` `CBRL EQ, >` (15 bytes) | `CMPI2 T, 5` `DROP` `CBRL NE, >` (8 bytes) |
| `x 0= IF` | `SET TZ` `CMPI2 T, 0` `DROP` `CBRL EQ, >` | `CMPI2 T, 0` `DROP` `CBRL NE, >` |
| `x 0< UNTIL` | `ASRI 31` `CMPI2 T, 0` `DROP` `CBRL EQ, <` | `CMPI2 T, 0` `DROP` `CBRL GE, <` |

The branch's condition is the comparison's, inverted (EQ NE, CS CC, HI LS, GE LT,
GT LE: the condition codes pair up, so it is `cc XOR 1`). `CASE ... OF` (`OVER = IF`)
gets the same.

Notes:
- `r13` holds the other operand in the wide forms; every word may use r0 .. r29
  (nothing is kept across words), so it is free there. In the kernel r13 is `LDA`'s.
- Flags differ slightly: `n -` as `ADDI2 T, -n` sets C as an add, not as a subtract.
  No FORTH word looks at the flags after `-`; code that does (`[ASM ... ASM]` right
  after a `-`) should write the subtract itself.
- `n LSHIFT` with n beyond 31, and `n *` with n not a power of 2, compile as before.
- The records (these, and those of the next section) are cleared whenever code is taken back, by `:` (`w_header`),
  `:NONAME`, `;` and `]` (so nothing fuses across `[ ... ]` or `[ASM ... ASM]`), and a
  branch target (`THEN`, `BEGIN`, a `LEAVE`'s end ...) in between stops it, as it
  stops the tail call.

### Pops and pushes that cancel

(2026-12-20) T and S are registers, the rest of the stack is in memory: every push
stores a word, every pop loads one. Many words end by popping S from memory, and the
next one pushes the same S straight back. `COMPILE,` (`c_inl`) remembers when the last
thing it compiled is a 1-byte pop of S (`P_POPEND`, `P_POPOP`), and a push after it
(`p_pop`: a literal, `DUP`, `R>`, `R@`, `I`, `J`, a user variable) takes the pop back
and leaves its own `DUP` out: S gets the result directly, and the memory is not touched.

| source | before | now | memory accesses |
|---|---|---|---|
| `DROP 5`, and `!` `C!` `+!` `2DROP` `>R` before a push (they end with a `DROP`) | `DROP DUP LIT8 5` | `LIT8 5` | 2 -> 0 |
| `+ 5` (`-` `AND` `OR` `XOR` the same) | `ADD DUP LIT8 5` | `ADD2 S, T` `LIT8 5` | 2 -> 0 |
| `NIP 5`, and `*` `MIN` `MAX` ... (they end with a `NIP`) | `NIP DUP LIT8 5` | `MOVR S, T` `LIT8 5` | 2 -> 0 |
| `+ DUP` | `ADD DUP` | `ADD2 S, T` `MOVR T, S` | 2 -> 0 |
| `DROP R@` | `DROP DUP MOVR T, R` | `MOVR T, R` | 2 -> 0 |

Some pairs of words become one instruction (`c_pair`, its table `p_pairs`):

| source | before | now | memory accesses |
|---|---|---|---|
| `OVER +` (`-` `AND` `OR` `XOR` the same) | `OVER ADD` | `ADD2 T, S` | 2 -> 0 |
| `DUP >R` | `DUP PUSH DROP` | `PUSH` | 3 -> 1 |
| `R> DROP` | `DUP POP DROP` | `RDROP` | 3 -> 1 |

Notes:
- It can be undone: `P_LITOP` keeps the pop that was taken back. In `+ 5 +` the `5`
  first cancels the first `+`'s pop, then fuses with the second `+`; `p_back` puts the
  `ADD` back, so the code is `ADD` `ADDI2 T, 5`.
- The flags after the two-register forms are those of the one-byte ones.
- The rules of the peephole hold here too: nothing across a branch target, `[ ... ]` or
  the start of a word. The words copied in count, primitives and
  short colon words alike; an `END-INLINE` word with a jump is copied as it is (it might
  jump to its own end).
- Some pairs get longer (`+ 5`: 4 -> 5 bytes, `+ DUP`: 2 -> 5), others shorter
  (`DROP 5`: 4 -> 2).

## Defining words

| word | its code at the xt | body |
|---|---|---|
| `:` | the compiled code, `RET` | - |
| `CREATE` | `DUP LIT24 xt+16 RET`: 6 bytes, one line | xt + 16 on |
| `VARIABLE` | as `CREATE`, INL 5 | one cell at xt + 16 |
| `CONSTANT` | `DUP LIT24 n RET`, INL 5; beyond 24 bits `DUP LIT24 low LITH high RET`, INL 7 | - |
| `DOES>` | the `CREATE`d word's line becomes `DUP LIT24 xt+16`, then a jump to the code after `DOES>` | xt + 16 on |
| `:NONAME` | as `:`, with no name: a header cell of 0 in front of the xt (no link, INL 0), in no word list; its xt on the stack | - |
| `VALUE` `2CONSTANT` | `CREATE` and `DOES>` (`editor.fs`): `DOES> @`, `DOES> 2@`; `TO` stores into the body (compiled: the body's address as a literal, then `!`) | one or two cells at xt + 16 |
| `CODE` | the flo32 code the assembler lays down (`asm.fs`, `assembler.md`) up to `END-CODE`: a header as `:` makes, HIDDEN until `END-CODE`; nothing added (the code ends with its own `RET,` or a jump) | - |
| `CODE` ... `END-INLINE` | as `CODE`, then a `RET`, and INL = the bytes of the code (1 .. 15): its callers get a copy of it, as a primitive | - |

`CREATE`'s code always fits the first line, so the body can always start at xt + 16,
and `DOES>` can rewrite the line in place, whatever the word was before.

`:` lays down the name and the header cell with HIDDEN set and makes the word the
newest of `CURRENT` (so `RECURSE` knows its xt); `;` clears HIDDEN. `:NONAME` sets
the same globals (`G_LAST` the xt, `STATE`, the LEAVE stack) without a name, so `;`,
`RECURSE` and the tail call work as in any colon definition.

## Loops in a line

`UNEXT` loops back within the line it is in (a 4-bit target, no memory fetch:
`../cpu/isa.md`). Since every word starts at a line, the compiler knows where the
lines are: a `FOR ... NEXT` whose body fits in the rest of the line becomes
`UNEXT`; otherwise `NEXT2` / `NEXT3`.

The kernel's own busy loops end with `UNEXT` too (2026-12-27): the word loops of `CMOVE`,
`CMOVE>` and `MOVE`, the fill of `CLG`, the blanking of `CLS`, `PAGE` and scrolling, the
copies of `SCREEN-SAVE` and `SCREEN-RESTORE`. In assembler:

            PUSH                    ; R to the return stack, T kept
            MOV2    R, r7           ; the count: the body runs r7 + 1 times
            .align  16
    @l:     STR     r1, r4
            INCWR   r4
            UNEXT   @l              ; at the end R is the old R again

`NEXT r7, @l` costs 2 ticks each time it jumps back, `UNEXT` none (fetch predicts it).
Measured on the board (ticks, before -> after): `CLG` 543,020 -> 372,568, `CLS` 30,644 ->
23,488, `SCREEN-SAVE` 74,272 -> 66,506, `SCREEN-RESTORE` 62,719 -> 55,656. `MOVE` by words,
up and down, with every length from 16 to 19,196 bytes in steps of 4: no word outside the
target written (the words just before and after it checked).

**This kernel needs a bitstream of 2026-12-27 or later**: until then a bug of the processor
made an interrupt right behind an `UNEXT` save R from before the countdown, so the loop ran once more, and
`MOVE` wrote a word too many. `FOR ... NEXT` compiled as `UNEXT` had the same fault
(`../cpu/cpu.md`, Forwarding).

## Control structures

What the compiling words lay down (`forth.s`). A forward branch is a `CBRL` (20-bit
offset: it reaches anywhere in a definition) whose offset `THEN`, `ELSE`, `REPEAT`,
`LOOP` fill in later. Each place a branch goes to is remembered (`G_LABEL`): `;`
makes no tail call into it.

| words | code |
|---|---|
| `IF` | `CMPI2 T, 0` `DROP` `CBRL EQ, >` (the flag dropped either way: `DROP` keeps the flags); right after a comparison: its flags (the peephole above) |
| `ELSE` | `CBRL A, >`, and the `IF` goes here |
| `BEGIN ... UNTIL` | `CMPI2 T, 0` `DROP` `CBRL EQ, <` (after a comparison: as `IF`) |
| `BEGIN ... AGAIN` | `CBRL A, <` |
| `WHILE ... REPEAT` | `IF`, then `AGAIN` and `THEN` |
| `DO` | `SWAP PUSH DROP PUSH DROP`: R = the index, under it the limit |
| `?DO` | `CMP`, the same, then `CBRL EQ` to the loop's end, as a `LEAVE` |
| `I`, `J` | `DUP MOVR T, R`; `DUP LDR3 T, RSP, 8` |
| `LOOP` | `LDR3 r0, RSP, 4` `INCR R` `CMP2 R, r0` `CBRL NE, <`, then `UNLOOP` (the limit loaded first: no load-use wait before `CMP2`) |
| `+LOOP` | the limit loaded first (`LDR3 r1, RSP, 4`), then the index - limit before and after the add: their signs differ: out (`XOR2`, `CBRL PL, <`) |
| `UNLOOP` | `LDR3 R, RSP, 8` `ADDI2 RSP, 8` (7 bytes, inlined) |
| `LEAVE` | `CBRL A, >` to the loop's `UNLOOP`; the compiler keeps the `LEAVE`s on the LEAVE stack (`LEAVES`), a 0 for each loop |
| `FOR ... NEXT` | `PUSH DROP`, then `UNEXT` when the body and the `NEXT` are in one line, else `NEXT2 R` / `NEXT3 R`: the body n + 1 times, `R@` the count |
| `EXIT` | `RET`; right after a call: the call becomes a jump (a tail call) |
| `." ..."`, `S" ..."`, `ABORT" ..."` | a call of `(.")`, `(S")`, `(ABORT")`, then the counted string; the word takes it from R and returns after it |
| `DOES>` | a call of `(DOES>)`; the code after it is the `DOES>` part |
| `CASE` `OF` `ENDOF` `ENDCASE` | `editor.fs`: `CASE` nothing (a 0 on the compiler's stack), `OF` as `OVER = IF DROP`, `ENDOF` as `ELSE`, `ENDCASE` a `DROP`, then a `THEN` for each `ENDOF` |

## The kernel's own words

The kernel (`forth.s`) is assembled, and its words get the same headers from a macro
(the assembler has `.macro`, `.align`):

    .macro  HEAD  hxt, hprev, hname, hlen, hflags, hinl
            .align  16
            .res    (12 - hlen) & 15        ; pad: name + header cell end at a line
            .ascii  hname
            .word   hprev + (hlen << 27) + (hinl << 23) + hflags
    hxt:                                    ; the xt: a 16-byte boundary
    .endmacro

            HEAD    w_dup, 0, "DUP", 3, 0, 1
            DUP
            RET

The assembler cannot fill in `hprev` (the word before in its thread) and `hlen` (the name's length)
itself: a `.res` cannot depend on a label difference, and an equate cannot be set
twice. `tools/heads.py` does it: `make` checks every `HEAD` (and `USERV`, `GLOBV`, the
same with a user or global variable's offset) before it assembles, `make heads` fills
them in. A new kernel word only needs its xt and its name right; write `_` for prev
and len and run `make heads`. It also writes the table `wl_init` (the end of `forth.s`),
where the word lists start after COLD; new words follow at HERE, right after the image.
