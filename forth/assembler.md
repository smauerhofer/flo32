# The assembler of the flo32 FORTH

The kernel has an assembler: the vocabulary **ASSEMBLER**, written in FORTH
(`asm.fs`). `forth.s` holds it as text between `wordlists.fs` and `editor.fs`
(`.incbin`), and COLD compiles all three before the banner, so it is there after every
start, with no block to load, and `editor.fs` can use it (`(CONS-L)` is a code word). Its instructions are those of `../cpu/isa.md`, the same as the C# assembler's
(`../toolchain`), written the FORTH way: the operands first, then the mnemonic.

| word | what |
|---|---|
| `CODE name ... END-CODE` | a word written in flo32 code; end the code with `RET,` (or a jump) |
| `CODE name ... END-INLINE` | the same, inlined: a `RET` is added, and callers get a copy of the code (1 .. 15 bytes) |
| `: name ... [ASM ... ASM] ... ;` | flo32 code in the middle of a colon definition |

`CODE` and `[ASM` put ASSEMBLER first in the search order; `END-CODE`, `END-INLINE`
and `ASM]` take it out again. In between, FORTH's words are still found (after
ASSEMBLER's): `HERE`, `'`, the numbers, a `CONSTANT`, any arithmetic you need to
work out an operand.

## Examples

    CODE SPIN ( u -- )            // a delay: u + 1 turns of one instruction
        PUSH, DROP,               // R = u (the return address below it)
        BEGIN, UNEXT,             // R <> 0: R = R - 1, again; else drop R
        RET,
    END-CODE                      // 0A 03 48 02 01

    CODE CELLS+ ( a n -- a' )     // a + 4n, inlined: no call where it is used
        2 LSLI, ADD,
    END-INLINE                    // 47 02 10 (01), INL 3

    CODE SUM ( a n -- sum )       // the sum of the n cells at a
        R0 T MOVR,  DROP,         // r0 = n
        R1 T MOVR,  0 LIT,        // r1 = a, T = 0
        BEGIN, R0 0 CMPI2, NE WHILE,
            R2 R1 LDR,  T R2 ADDR,  R1 INCWR,  R0 DECR,
        REPEAT,
        RET,
    END-CODE

    VARIABLE HITS
    CODE HIT ( -- )               // HITS + 1
        R0 HITS LDA,              // r0 = the variable's address
        R1 R0 LDR,  R1 INCR,  R1 R0 STR,
        RET,
    END-CODE

    CODE 2EMIT ( c -- )           // the character twice
        DUP,  ' EMIT CALL,        // a call of a FORTH word
        ' EMIT GOTO,              // the last one a jump (EMIT's RET returns)
    END-CODE

    : SCALE ( a n -- a' )  1+ [ASM 2 LSLI, ADD, ASM] ;

`' SPIN 16 DUMP` shows the code. Every word of ASSEMBLER, with its stack effect, is
in `reference.md` (the section ASSEMBLER).

## The syntax

The operands come in the order `isa.md` writes them, the destination first, then the
mnemonic with a comma:

| isa.md | FORTH |
|---|---|
| `MOVR r5, T` | `R5 T MOVR,` |
| `ADD3 r1, r2, r3` | `R1 R2 R3 ADD3,` |
| `LDR3 r1, FP, -8` | `R1 FP -8 LDR3,` |
| `LDR3 r1, r2, r3` | `R1 R2 R3 LDR3,` |
| `ADDI2 r1, -5` | `R1 -5 ADDI2,` |
| `SET2 r3, HS` | `R3 HS SET2,` |
| `TTAG 3, 1` | `3 1 TTAG,` |
| `CBR NE, loop` | `NE loop CBR,` |
| `LIT8 -1` | `-1 LIT8,` |

**Registers** are constants: `R0 .. R31`, `T S R L`, `PC`, and those of stage 3:
`FP TMPL TMPH ST HLIM VEC LSP LSPL LSPH PSP RSP PSPL PSPH RSPL RSPH IPSP IRSP IPSPL
IPSPH IRSPL IRSPH`. Each is its 6-bit selector + $100, so a register and a number are
told apart: `LDR3,` takes either as its offset (a register, or a constant -128 ..
127), and a number where a register belongs is an error. In ASSEMBLER, `R0` is the
register; FORTH's user variable `R0` is not found while assembling.

**Conditions** are constants 0 .. 15: `EQ NE CS HS CC LO MI PL VS VC HI LS GE LT GT LE
A TZ` (`HS` = `CS`, `LO` = `CC`; isa.md, CJMPL). `LS` too is ASSEMBLER's while
assembling (the condition, not FILE's `LS`).

The instructions, all of `isa.md`:

| group | words | operands |
|---|---|---|
| no operands | `NOP, RET, DUP, DROP, SWAP, OVER, DIP, NIP, TUCK, DRIP, PUSH, POP, PUSHS, POPS, ROT, DROT, ADD, ADC, SUB, SBC, CSUB, DIVS, MUL, SMUL, AND, OR, XOR, INV, NEG, MULS, CMP, EXEC, ASL, ASR, LSL, LSR, ROL, ROR, ROLC, RORC, INC, DEC, INCW, DECW, CAR, CDR, RPLACA, RPLACD, LEAVE, CONS, TADD, TSUB, LPUSH, LPOP, RTI, WAIT, PUSHF, POPF, RDUP, RDROP, SKIP,` | - |
| the flags | `CLRC, SETC, CLRZ, SETZ, CLRN, SETN, CLRV, SETV, CLRE, SETE,` | - |
| constants | `LIT8, LIT16, LIT24, LITH, LIT,` | `n` (`LIT,` the shortest: LIT8, LIT16, LIT24, or LIT24 + LITH) |
| | `LSLI, LSRI, ASRI, ROLI, RORI,` | `n` 0 .. 31 |
| | `ENTER, ENTER2, ENTER3, INTR, EXC,` | `u` |
| | `TTAG,` | `mask value` |
| | `SET, SETB,` | `cond` |
| T and a register | `MOVR, ADDR, ADCR, SUBR, SBCR, ANDR, ORR, XORR, CMPR,` | `dst src`, one of them `T` |
| one register | `INCR, DECR, INCWR, DECWR,` | `reg` |
| | `ADDI2, CMPI2, MOVI2,` | `reg n` (-128 .. 127) |
| | `SET2, SETB2,` | `reg cond` |
| two registers | `MOV2, ABS, CLZ, PCNT, RBIT, ADD2, ADC2, SUB2, SBC2, AND2, OR2, XOR2, CMP2, LSL2, LSR2, ASR2, ROL2, ROR2, MIN2, MAX2, MINU2, MAXU2,` | `dst src` |
| three registers | `ADD3, ADC3, SUB3, SBC3, AND3, OR3, XOR3, CMP3, LSL3, LSR3, ASR3, ROL3, ROR3, MIN3, MAX3, MINU3, MAXU3,` | `dst src1 src2` |
| load, store | `LDRB, LDRSB, LDRH, LDRSH, LDR, STRB, STRH, STR,` | `data addr` |
| | `LDRB3, LDRSB3, LDRH3, LDRSH3, LDR3, STRB3, STRH3, STR3,` | `data base off` (off a register or -128 .. 127) |
| calls, jumps | `JSRS, JSR, JSRL, JMPS, JMP, JMPL,` and `CALL, GOTO,` (the shortest that reaches) | `a` |
| branches | `CBR, CBRL,` and `BR,` (CBR, or CBRL, when that does not reach) | `cond a` |
| in the line | `CJMPL,` | `cond a` (a in the same 16-byte line) |
| | `UNEXT,` | `a` (in the same line) |
| loops | `NEXT2, NEXT3,` and `NEXT,` (the one that reaches) | `reg a` |
| a constant into a register | `LDA,` | `reg x`: r0 .. r31 = any 32-bit x (`MOVI2,`, or `DUP, LIT, MOVR, DROP,`: T and the stacks stay) |
| padding | `LINE,` | a SKIP and 0s to the start of the next line (nothing at a line's start) |

The assembler checks what `isa.md` forbids: a register where only the register file
will do (`ABS, MIN2, LDR, ...`'s data), two registers of stage 3 in one instruction,
`STR3,` of three registers of the file, a target out of reach or not in the line, a
constant out of its range. Every error is an `ABORT"` with a message that starts
`asm:`.

## Addresses, branches and the line rule

A branch, a call or a loop instruction takes the **address** it goes to, as a number
on the stack: `HERE`, what `BEGIN,` left there, or a word's xt (`' EMIT CALL,`). The
assembler works out the offset from the next instruction itself.

**Every instruction keeps the line rule** (`dictionary.md`). Each word builds its
instruction in one cell (4 bytes, the opcode in bits 7..0) and `INS,` lays it down: when it
would cross the end of a 16-byte line and its bytes past the end are all 0, they are left
out (fetch reads them as 0 and goes on at the next line); else a SKIP ($3C) pads up to the
line's end first (the bytes after it are 0 and never fetched), 1 tick however
long the padding. A branch, a call or a loop to an address always gets all its bytes. A `CODE` word's code starts at a line (every word's does). An address
taken with `HERE` or `BEGIN,` just before an instruction that gets padded points at the
SKIP: it goes on to the instruction.

`SKIP,` lays down a single SKIP; HERE stays in the line. Its two uses:

1. **a loop in one line, for UNEXT**: `LINE,` (a SKIP and 0s) in front of the loop
   makes it start at a line, so its body and its `UNEXT,` fit in the 16 bytes;
2. **code jumped over**: what follows `SKIP,` in its line is not run through, but a
   jump into it (`CJMPL,`, a call, ...) gets there: e.g. a short entry point that only a
   branch reaches, with no `B,` around it.
For `CJMPL,` and `UNEXT,` the target must be in the instruction's own line; if a
loop does not fit the rest of the line, `LINE,` first starts a fresh one.

**Structured control**, as FORTH's, with the addresses on the stack while assembling:

| words | code |
|---|---|
| `cond IF, ... THEN,` | `CBRL` with the opposite condition over the part: it runs when cond holds |
| `cond IF, ... ELSE, ... THEN,` | and a `CBRL A` over the `ELSE,` part |
| `AHEAD, ... THEN,` | a jump forward (`CBRL A`) |
| `BEGIN, ... cond UNTIL,` | back while cond does not hold (`CBR` or `CBRL`) |
| `BEGIN, ... AGAIN,` | back always (`JMPS` / `JMP` / `JMPL`) |
| `BEGIN, ... cond WHILE, ... REPEAT,` | on while cond holds |

`A` and `TZ` have no opposite, so they cannot be the condition of `IF, WHILE,
UNTIL,`; test T with `T 0 CMPI2,` and `EQ` / `NE` instead. `END-CODE` checks that the
stack is as deep as at `CODE`: an `IF,` without its `THEN,` is an error there.

## Code words

A word in flo32 code is called as any word is (`JSRS` / `JSR` / `JSRL`) and goes back
with `RET`. On entry:

| | |
|---|---|
| T, S | the top two of the parameter stack (registers); the rest is in memory at PSP |
| R | the top of the return stack: the return address (`RET,` jumps to it) |
| r0 .. r29 | free: no word keeps them across a call (r13 too) |
| r30, r31 | GP and UP (the globals, the running task's user area): **keep them** |

The stacks are the hardware's: `DUP, DROP, SWAP, PUSH, POP, ...` work on them as in a
colon definition, and their limits are checked (an overflow or underflow is the usual
`THROW`). A code word may call FORTH words (`' name CALL,`): the call pushes R as any
call does, so the code word's own return address is safe below it.

**`END-INLINE`** adds the `RET` and sets the word's INL (`dictionary.md`): the
compiler copies the code into its callers. That code must not depend on where it is:
no calls, and no branches at all (`CJMPL` and `UNEXT` go to an offset in their line,
and a copy lands elsewhere in a line). At most 15 bytes (else an error).

**`[ASM ... ASM]`** in a colon definition: `[ASM` stops compiling (as `[`) and puts
ASSEMBLER first; `ASM]` takes it out and compiles again (as `]`). What it lays down is
part of the definition: the compiler's code and yours follow each other, so the stack
is the program's at that point (T, S, R as above; inside a `DO` loop R is the index).

A `CODE` word is hidden until `END-CODE` (as `:` until `;`). After an error in the
middle of one, ASSEMBLER is still first in the search order: `PREVIOUS` (or `ONLY
FORTH`) puts it back.

## What it does not do

- no labels by name: an address is a number on the stack (keep one in a `VALUE` if you
  need it later, defined before the `CODE`)
- no `;CODE` (a defining word's run-time part in code): write the `DOES>` part in
  FORTH and call a code word from it
- no disassembler (`DUMP` shows the bytes)
