// asm.fs: the ASSEMBLER vocabulary, flo32 code from FORTH. Part of the kernel: forth.s
// holds this text after wordlists.fs and before editor.fs (.incbin), and COLD compiles
// them, one after the other, so editor.fs and everything after it can use CODE.
//
//   CODE name ... END-CODE      a word written in flo32 code (end it with RET, or a jump)
//   CODE name ... END-INLINE    the same, inlined into its callers (1 .. 15 bytes)
//   : name ... [ASM ... ASM] ... ;   flo32 code in the middle of a colon definition
//
// The instructions are those of ../cpu/isa.md. Each is a word named after its
// mnemonic with a comma (ADD, LDR3, CBR,), the operands in front of it in the order
// isa.md writes them (the destination first):
//
//     isa.md                  FORTH
//     MOVR    r5, T           R5 T MOVR,
//     ADD3    r1, r2, r3      R1 R2 R3 ADD3,
//     LDR3    r1, FP, -8      R1 FP -8 LDR3,
//     LDR3    r1, r2, r3      R1 R2 R3 LDR3,
//     CBR     NE, loop        NE loop CBR,       (loop: an address on the stack)
//
// A register is a constant (R0 .. R31, T, S, R, L, PC, PSP, ...: its selector + $100,
// so a register and a number are told apart); a condition is a constant 0 .. 15 (EQ,
// NE, ... A, TZ). Every instruction keeps the line rule: when it would cross the end of
// a 16-byte line, its bytes past the end are left out if they are all 0 (fetch reads them
// as 0), else a SKIP ($3C) and 0s pad to the line's end first. A branch or a call takes the
// address it goes to (HERE, BEGIN,, a word's xt: ' DUP CALL,); a forward branch is
// IF, .. THEN, (structured, as FORTH's). The code of a CODE word starts at a line,
// as every word's.
//
// A code word: T, S and R are the registers T, S, R (R the return address: RET, goes
// back); the parameter stack below S is at PSP. r0 .. r29 are free, r30 (GP) and r31
// (UP) must stay as they are. Errors: ABORT" with "asm: ...".
//
// Every word has a comment line in front of it, "// NAME ( stack ) what it does":
// tools/reference.py makes reference.md of them. The stack effects are those while
// assembling.

DECIMAL

// ASSEMBLER ( -- ) the vocabulary of the assembler's words (the registers, the
// conditions, the instructions): CODE and [ASM put it first in the search order
VOCABULARY ASSEMBLER
ALSO ASSEMBLER DEFINITIONS

// ================================================================ laying down code
// B, ( x -- ) the low byte of x at HERE
: B, ( x -- )  $FF AND C, ;
// LE, ( x n -- ) the n low bytes of x at HERE, the lowest first (little-endian)
: LE, ( x n -- )  0 ?DO DUP B, 8 RSHIFT LOOP DROP ;
// LINE, ( -- ) a SKIP ($3C) and 0s up to the start of the next line (nothing at a
// line's start): fetch goes on at the next line, 1 tick however long the padding
: LINE, ( -- )  HERE 15 AND IF $3C C, BEGIN HERE 15 AND WHILE 0 C, REPEAT THEN ;
// The 4-byte buffer of an instruction is a cell x: the opcode in bits 7..0, byte 1 above it ...
// ILEN ( x -- n ) the length of the instruction x, 1 .. 4 (bits 7..6 of its opcode)
: ILEN ( x -- n )  6 RSHIFT 3 AND 1+ ;
// CUT ( x -- x n ) how many bytes of the instruction x go to HERE: its length; fewer,
// up to the line's end, when the others are all 0 (fetch reads them as 0 and goes on
// at the next line: the line rule); 0 when it does not fit here
: CUT ( x -- x n )
    DUP ILEN  16 HERE 15 AND -                 ( x len left )
    2DUP > IF NIP 2DUP 8 * RSHIFT IF DROP 0 THEN ELSE DROP THEN ;
// INS, ( x -- ) the instruction x at HERE, whichever it is (bytes above its length do
// not matter): cut off at the line's end, or LINE, first, when it does not fit
: INS, ( x -- )
    4 OVER ILEN - 8 * TUCK LSHIFT SWAP RSHIFT  // its bytes only
    CUT DUP 0= IF DROP LINE, CUT THEN LE, ;
// >B ( x b -- x' ) the byte b below the bytes x
: >B ( x b -- x' )  $FF AND SWAP 8 LSHIFT OR ;
// ROOM ( n -- ) room for all n bytes of a branch or a call in this line, before its
// offset is worked out (REL): LINE, first if it would cross the line's end
: ROOM ( n -- )  HERE 15 AND + 16 > IF LINE, THEN ;
// AT ( n -- a ) where a branch of n bytes would start (after ROOM's padding)
: AT ( n -- a )  HERE TUCK 15 AND + 16 > IF 15 OR 1+ THEN ;
// OP1 ( b0 -- ) a 1-byte instruction
: OP1 ( b0 -- )  INS, ;
// OP2 ( b1 b0 -- ) a 2-byte instruction, b0 its opcode byte
: OP2 ( b1 b0 -- )  >B INS, ;
// OP3 ( b2 b1 b0 -- ) a 3-byte instruction
: OP3 ( b2 b1 b0 -- )  -ROT >B SWAP >B INS, ;
// OP4 ( b3 b2 b1 b0 -- ) a 4-byte instruction
: OP4 ( b3 b2 b1 b0 -- )  2SWAP >B ROT >B SWAP >B INS, ;

// ================================================================ operands
// FITS? ( n bits -- f ) n fits in a signed field of that many bits
: FITS? ( n bits -- f )  1 SWAP 1- LSHIFT DUP NEGATE SWAP WITHIN ;
// ?FITS ( n bits -- n ) n, or the error "asm: out of reach" when it does not fit
: ?FITS ( n bits -- n )  OVER SWAP FITS? 0= ABORT" asm: out of reach" ;
// IMM8 ( n -- b ) a signed 8-bit constant (-128 .. 127) as a byte
: IMM8 ( n -- b )  DUP -128 128 WITHIN 0= ABORT" asm: not -128 .. 127" $FF AND ;
// U8 ( u -- b ) an unsigned 8-bit constant (0 .. 255)
: U8 ( u -- b )  DUP 0 256 WITHIN 0= ABORT" asm: not 0 .. 255" ;
// REG? ( x -- f ) x is a register (a selector + $100)
: REG? ( x -- f )  $100 $140 WITHIN ;
// REG ( x -- sel ) the register's 6-bit selector (not a register: an error)
: REG ( x -- sel )  DUP REG? 0= ABORT" asm: not a register" $3F AND ;
// FREG ( x -- sel ) a register of the register file: r0 .. r31, T, S, R, L
: FREG ( x -- sel )  REG DUP $24 < 0= ABORT" asm: only r0 .. r31, T, S, R, L" ;
// S3? ( sel -- f ) a register of stage 3 (PSP, RSP, FP, TMPL, ST, ...: not the
// register file, not PC)
: S3? ( sel -- f )  DUP $24 < 0= SWAP $27 <> AND ;
// ?ONE-S3 ( x1 x2 -- x1 x2 ) at most one of the two registers of stage 3
: ?ONE-S3 ( x1 x2 -- x1 x2 )
    2DUP REG S3? SWAP REG S3? AND ABORT" asm: two registers of stage 3" ;
// AREG ( x -- sel ) an address register of LDR, STR: r0 .. r31, T, S, R, L, PC, PSP,
// RSP, FP
: AREG ( x -- sel )
    REG DUP $24 <  OVER $26 = OR  OVER $27 = OR  OVER $30 = OR  OVER $32 = OR
    0= ABORT" asm: not an address register" ;
// COND ( c -- c ) a condition, 0 .. 15
: COND ( c -- c )  DUP 0 16 WITHIN 0= ABORT" asm: not a condition" ;
// NOT-COND ( c -- c' ) the opposite condition (EQ NE, CS CC, ...; A and TZ have none)
: NOT-COND ( c -- c' )  COND DUP 14 < 0= ABORT" asm: A, TZ have no opposite" 1 XOR ;
// REL ( a n -- off ) the offset from the next instruction to a, for an instruction of
// n bytes laid down next
: REL ( a n -- off )  DUP AT + - ;

// ================================================================ registers
// A register: its 6-bit selector (../cpu/isa.md, MOVR) + $100
// REG: ( sel "name" -- ) a register named name (a constant: sel + $100)
: REG: ( sel "name" -- )  $100 + CONSTANT ;
// R0 ( -- reg ) register r0
0 REG: R0
// R1 ( -- reg ) register r1
1 REG: R1
// R2 ( -- reg ) register r2
2 REG: R2
// R3 ( -- reg ) register r3
3 REG: R3
// R4 ( -- reg ) register r4
4 REG: R4
// R5 ( -- reg ) register r5
5 REG: R5
// R6 ( -- reg ) register r6
6 REG: R6
// R7 ( -- reg ) register r7
7 REG: R7
// R8 ( -- reg ) register r8
8 REG: R8
// R9 ( -- reg ) register r9
9 REG: R9
// R10 ( -- reg ) register r10
10 REG: R10
// R11 ( -- reg ) register r11
11 REG: R11
// R12 ( -- reg ) register r12
12 REG: R12
// R13 ( -- reg ) register r13
13 REG: R13
// R14 ( -- reg ) register r14
14 REG: R14
// R15 ( -- reg ) register r15
15 REG: R15
// R16 ( -- reg ) register r16
16 REG: R16
// R17 ( -- reg ) register r17
17 REG: R17
// R18 ( -- reg ) register r18
18 REG: R18
// R19 ( -- reg ) register r19
19 REG: R19
// R20 ( -- reg ) register r20
20 REG: R20
// R21 ( -- reg ) register r21
21 REG: R21
// R22 ( -- reg ) register r22
22 REG: R22
// R23 ( -- reg ) register r23
23 REG: R23
// R24 ( -- reg ) register r24
24 REG: R24
// R25 ( -- reg ) register r25
25 REG: R25
// R26 ( -- reg ) register r26
26 REG: R26
// R27 ( -- reg ) register r27
27 REG: R27
// R28 ( -- reg ) register r28
28 REG: R28
// R29 ( -- reg ) register r29
29 REG: R29
// R30 ( -- reg ) register r30 (GP: keep it)
30 REG: R30
// R31 ( -- reg ) register r31 (UP: keep it)
31 REG: R31
// T ( -- reg ) register T, the top of the parameter stack
$20 REG: T
// S ( -- reg ) register S, the second of the parameter stack
$21 REG: S
// R ( -- reg ) register R, the top of the return stack
$22 REG: R
// L ( -- reg ) register L, the Lisp heap pointer
$23 REG: L
// FP ( -- reg ) register FP, the frame pointer (stage 3)
$26 REG: FP
// PC ( -- reg ) register PC: as a source the next instruction's address, as a destination a jump
$27 REG: PC
// TMPL ( -- reg ) register TMPL (stage 3; MULS, DIVS)
$28 REG: TMPL
// TMPH ( -- reg ) register TMPH (stage 3)
$29 REG: TMPH
// ST ( -- reg ) register ST, the status register: bits 3..0 V N Z C (stage 3)
$2A REG: ST
// HLIM ( -- reg ) register HLIM, the heap limit of CONS (stage 3)
$2B REG: HLIM
// VEC ( -- reg ) register VEC, the vector table (stage 3)
$2C REG: VEC
// LSP ( -- reg ) register LSP, the Lisp stack pointer (stage 3)
$2D REG: LSP
// LSPL ( -- reg ) register LSPL, the Lisp stack's lowest (stage 3)
$2E REG: LSPL
// LSPH ( -- reg ) register LSPH, the Lisp stack's highest (stage 3)
$2F REG: LSPH
// PSP ( -- reg ) register PSP, the parameter stack pointer (stage 3)
$30 REG: PSP
// RSP ( -- reg ) register RSP, the return stack pointer (stage 3)
$32 REG: RSP
// PSPL ( -- reg ) register PSPL, PSP's lowest (stage 3)
$34 REG: PSPL
// PSPH ( -- reg ) register PSPH, PSP's highest (stage 3)
$35 REG: PSPH
// RSPL ( -- reg ) register RSPL, RSP's lowest (stage 3)
$36 REG: RSPL
// RSPH ( -- reg ) register RSPH, RSP's highest (stage 3)
$37 REG: RSPH
// IPSP ( -- reg ) register iPSP, the interrupts' PSP (stage 3)
$38 REG: IPSP
// IRSP ( -- reg ) register iRSP, the interrupts' RSP (stage 3)
$3A REG: IRSP
// IPSPL ( -- reg ) register iPSPL (stage 3)
$3C REG: IPSPL
// IPSPH ( -- reg ) register iPSPH (stage 3)
$3D REG: IPSPH
// IRSPL ( -- reg ) register iRSPL (stage 3)
$3E REG: IRSPL
// IRSPH ( -- reg ) register iRSPH (stage 3)
$3F REG: IRSPH

// ================================================================ conditions
// EQ ( -- cond ) the condition 0: Z = 1 (equal)
0 CONSTANT EQ
// NE ( -- cond ) the condition 1: Z = 0 (not equal)
1 CONSTANT NE
// CS ( -- cond ) the condition 2: C = 1
2 CONSTANT CS
// HS ( -- cond ) the condition 2: C = 1: higher or same (unsigned >=)
2 CONSTANT HS
// CC ( -- cond ) the condition 3: C = 0
3 CONSTANT CC
// LO ( -- cond ) the condition 3: C = 0: lower (unsigned <)
3 CONSTANT LO
// MI ( -- cond ) the condition 4: N = 1
4 CONSTANT MI
// PL ( -- cond ) the condition 5: N = 0
5 CONSTANT PL
// VS ( -- cond ) the condition 6: V = 1
6 CONSTANT VS
// VC ( -- cond ) the condition 7: V = 0
7 CONSTANT VC
// HI ( -- cond ) the condition 8: C = 1 and Z = 0: higher (unsigned >)
8 CONSTANT HI
// LS ( -- cond ) the condition 9: C = 0 or Z = 1: lower or same (unsigned <=)
9 CONSTANT LS
// GE ( -- cond ) the condition 10: N = V (signed >=)
10 CONSTANT GE
// LT ( -- cond ) the condition 11: N <> V (signed <)
11 CONSTANT LT
// GT ( -- cond ) the condition 12: Z = 0 and N = V (signed >)
12 CONSTANT GT
// LE ( -- cond ) the condition 13: Z = 1 or N <> V (signed <=)
13 CONSTANT LE
// A ( -- cond ) the condition 14: always
14 CONSTANT A
// TZ ( -- cond ) the condition 15: T (SET2: the register) is 0, whatever the flags
15 CONSTANT TZ

// ================================================================ no operands
// OP1: ( b0 "name" -- ) an instruction of one byte b0 named name
: OP1: ( b0 "name" -- )  CREATE C,  DOES> C@ OP1 ;
// NOP, ( -- ) NOP ($00): no operation
$00 OP1: NOP,
// RET, ( -- ) RET ($01): PC = R, pop the return stack into R
$01 OP1: RET,
// DUP, ( -- ) DUP ($02): push S, S = T
$02 OP1: DUP,
// DROP, ( -- ) DROP ($03): T = S, pop into S
$03 OP1: DROP,
// SWAP, ( -- ) SWAP ($04): exchange S and T
$04 OP1: SWAP,
// OVER, ( -- ) OVER ($05): push S, exchange S and T
$05 OP1: OVER,
// DIP, ( -- ) DIP ($06): push S; S and T stay
$06 OP1: DIP,
// NIP, ( -- ) NIP ($07): pop into S; T stays
$07 OP1: NIP,
// TUCK, ( -- ) TUCK ($08): push T; S and T stay
$08 OP1: TUCK,
// DRIP, ( -- ) DRIP ($09): pop into T; S stays
$09 OP1: DRIP,
// PUSH, ( -- ) PUSH ($0A): push R, R = T
$0A OP1: PUSH,
// POP, ( -- ) POP ($0B): T = R, pop into R
$0B OP1: POP,
// PUSHS, ( -- ) PUSHS ($0C): push R, R = S
$0C OP1: PUSHS,
// POPS, ( -- ) POPS ($0D): S = R, pop into R
$0D OP1: POPS,
// ROT, ( -- ) ROT ($0E): ( a b c -- b c a )
$0E OP1: ROT,
// DROT, ( -- ) DROT ($0F): ( a b c -- c a b )
$0F OP1: DROT,
// ADD, ( -- ) ADD ($10): T = S + T, pop into S
$10 OP1: ADD,
// ADC, ( -- ) ADC ($11): T = S + T + C, pop into S
$11 OP1: ADC,
// SUB, ( -- ) SUB ($12): T = S - T, pop into S
$12 OP1: SUB,
// SBC, ( -- ) SBC ($13): T = S - T - (1 - C), pop into S
$13 OP1: SBC,
// CSUB, ( -- ) CSUB ($14): T = T - S if no borrow
$14 OP1: CSUB,
// DIVS, ( -- ) DIVS ($15): one step of a 64 / 32 division
$15 OP1: DIVS,
// MUL, ( -- ) MUL ($16): {S, T} = S * T, unsigned
$16 OP1: MUL,
// SMUL, ( -- ) SMUL ($17): {S, T} = S * T, signed
$17 OP1: SMUL,
// AND, ( -- ) AND ($18): T = S & T, pop into S
$18 OP1: AND,
// OR, ( -- ) OR ($19): T = S | T, pop into S
$19 OP1: OR,
// XOR, ( -- ) XOR ($1A): T = S ^ T, pop into S
$1A OP1: XOR,
// INV, ( -- ) INV ($1B): T = ~T
$1B OP1: INV,
// NEG, ( -- ) NEG ($1C): T = 0 - T
$1C OP1: NEG,
// MULS, ( -- ) MULS ($1D): one step of a 32 x 32 multiply
$1D OP1: MULS,
// CMP, ( -- ) CMP ($1E): the flags of S - T
$1E OP1: CMP,
// EXEC, ( -- ) EXEC ($1F): exchange R and PC
$1F OP1: EXEC,
// ASL, ( -- ) ASL ($20): T << 1, bit 31 kept
$20 OP1: ASL,
// ASR, ( -- ) ASR ($21): T >> 1, the sign kept
$21 OP1: ASR,
// LSL, ( -- ) LSL ($22): T << 1
$22 OP1: LSL,
// LSR, ( -- ) LSR ($23): T >> 1, 0 in
$23 OP1: LSR,
// ROL, ( -- ) ROL ($24): T rotated left
$24 OP1: ROL,
// ROR, ( -- ) ROR ($25): T rotated right
$25 OP1: ROR,
// ROLC, ( -- ) ROLC ($26): T rotated left through C
$26 OP1: ROLC,
// RORC, ( -- ) RORC ($27): T rotated right through C
$27 OP1: RORC,
// INC, ( -- ) INC ($28): T = T + 1
$28 OP1: INC,
// DEC, ( -- ) DEC ($29): T = T - 1
$29 OP1: DEC,
// INCW, ( -- ) INCW ($2A): T = T + 4
$2A OP1: INCW,
// DECW, ( -- ) DECW ($2B): T = T - 4
$2B OP1: DECW,
// CAR, ( -- ) CAR ($2C): T = the word at T - 1
$2C OP1: CAR,
// CDR, ( -- ) CDR ($2D): T = the word at T + 3
$2D OP1: CDR,
// RPLACA, ( -- ) RPLACA ($2E): the word at T - 1 = S
$2E OP1: RPLACA,
// RPLACD, ( -- ) RPLACD ($2F): the word at T + 3 = S
$2F OP1: RPLACD,
// LEAVE, ( -- ) LEAVE ($30): RSP = FP, pop FP (drops ENTER's frame)
$30 OP1: LEAVE,
// CONS, ( -- ) CONS ($31): ( car cdr -- cell ) a cell at L
$31 OP1: CONS,
// TADD, ( -- ) TADD ($32): ADD, V also for a non-fixnum
$32 OP1: TADD,
// TSUB, ( -- ) TSUB ($33): SUB, V also for a non-fixnum
$33 OP1: TSUB,
// LPUSH, ( -- ) LPUSH ($34): push T onto the Lisp stack, then DROP
$34 OP1: LPUSH,
// LPOP, ( -- ) LPOP ($35): DUP, then pop the Lisp stack into T
$35 OP1: LPOP,
// RTI, ( -- ) RTI ($36): return from an interrupt
$36 OP1: RTI,
// WAIT, ( -- ) WAIT ($37): wait for a device's interrupt
$37 OP1: WAIT,
// PUSHF, ( -- ) PUSHF ($38): push R, R = ST
$38 OP1: PUSHF,
// POPF, ( -- ) POPF ($39): ST = R (the flags, E), pop into R
$39 OP1: POPF,
// RDUP, ( -- ) RDUP ($3A): push R; R stays
$3A OP1: RDUP,
// RDROP, ( -- ) RDROP ($3B): pop the return stack into R
$3B OP1: RDROP,
// SKIP, ( -- ) SKIP ($3C): go on at the start of the next line. What is laid down after
// it in this line is not run through, but a jump into it gets there (to start a loop
// at a line, for UNEXT, LINE, does it)
$3C OP1: SKIP,

// ================================================================ the flags (EXT)
// EXT: ( b1 "name" -- ) an EXT instruction ($7F) with byte 1 b1 named name
: EXT: ( b1 "name" -- )  CREATE C,  DOES> C@ $7F OP2 ;
// CLRC, ( -- ) CLRC ($7F $00): C = 0
$00 EXT: CLRC,
// SETC, ( -- ) SETC ($7F $01): C = 1
$01 EXT: SETC,
// CLRZ, ( -- ) CLRZ ($7F $02): Z = 0
$02 EXT: CLRZ,
// SETZ, ( -- ) SETZ ($7F $03): Z = 1
$03 EXT: SETZ,
// CLRN, ( -- ) CLRN ($7F $04): N = 0
$04 EXT: CLRN,
// SETN, ( -- ) SETN ($7F $05): N = 1
$05 EXT: SETN,
// CLRV, ( -- ) CLRV ($7F $06): V = 0
$06 EXT: CLRV,
// SETV, ( -- ) SETV ($7F $07): V = 1
$07 EXT: SETV,
// CLRE, ( -- ) CLRE ($7F $08): E = 0
$08 EXT: CLRE,
// SETE, ( -- ) SETE ($7F $09): E = 1
$09 EXT: SETE,

// ================================================================ constants
// LIT8, ( n -- ) LIT8 ($40): T = n, -128 .. 127 (T replaced: DUP, first to push)
: LIT8, ( n -- )  IMM8 $40 OP2 ;
// LIT16, ( n -- ) LIT16 ($80): T = n, -32768 .. 32767
: LIT16, ( n -- )  16 ?FITS DUP 8 RSHIFT SWAP $80 OP3 ;
// LIT24, ( n -- ) LIT24 ($C0): T = n, a signed 24-bit constant
: LIT24, ( n -- )  24 ?FITS DUP 16 RSHIFT OVER 8 RSHIFT ROT $C0 OP4 ;
// LITH, ( u -- ) LITH ($45): T bits 31..24 = u (0 .. 255), the rest of T stays
: LITH, ( u -- )  U8 $45 OP2 ;
// LIT, ( x -- ) T = x, the shortest way: LIT8, LIT16, LIT24, or LIT24 and LITH (T
// replaced: DUP, first to push)
: LIT, ( x -- )
    DUP 8 FITS? IF LIT8, EXIT THEN
    DUP 16 FITS? IF LIT16, EXIT THEN
    DUP 24 FITS? IF LIT24, EXIT THEN
    DUP $FFFFFF AND $800000 XOR $800000 - LIT24,  24 RSHIFT LITH, ;
// SHI: ( op "name" -- ) a shift of T by a constant (SHI, $47) named name
: SHI: ( op "name" -- )  CREATE C,
    DOES> C@ 5 LSHIFT SWAP DUP 0 32 WITHIN 0= ABORT" asm: not 0 .. 31" OR $47 OP2 ;
// LSLI, ( n -- ) LSLI ($47): T = T << n (n 0 .. 31)
0 SHI: LSLI,
// LSRI, ( n -- ) LSRI ($47): T = T >> n, 0s in (n 0 .. 31)
1 SHI: LSRI,
// ASRI, ( n -- ) ASRI ($47): T = T >> n, the sign kept (n 0 .. 31)
2 SHI: ASRI,
// ROLI, ( n -- ) ROLI ($47): T rotated left by n (n 0 .. 31)
3 SHI: ROLI,
// RORI, ( n -- ) RORI ($47): T rotated right by n (n 0 .. 31)
4 SHI: RORI,
// TTAG, ( mask value -- ) TTAG ($87): Z = ((T & mask) = (value & mask)), the low 8 bits
: TTAG, ( mask value -- )  U8 SWAP U8 $87 OP3 ;
// ENTER, ( u -- ) ENTER ($46): a frame of u words (0 .. 255) on the return stack
: ENTER, ( u -- )  U8 $46 OP2 ;
// ENTER2, ( u -- ) ENTER2 ($86): a frame of u words (0 .. 65535)
: ENTER2, ( u -- )
    DUP 0 $10000 WITHIN 0= ABORT" asm: not 0 .. 65535"  DUP 8 RSHIFT SWAP $86 OP3 ;
// ENTER3, ( u -- ) ENTER3 ($C6): a frame of u words (0 .. $FFFFFF)
: ENTER3, ( u -- )
    DUP 0 $1000000 WITHIN 0= ABORT" asm: not 0 .. $FFFFFF"
    DUP 16 RSHIFT OVER 8 RSHIFT ROT $C6 OP4 ;
// INTR, ( u -- ) INTR ($49): interrupt u (0 .. 255), through VEC + 4u
: INTR, ( u -- )  U8 $49 OP2 ;
// EXC, ( u -- ) EXC ($4A): exception u (0 .. 255), through VEC + 4u
: EXC, ( u -- )  U8 $4A OP2 ;
// SET, ( cond -- ) SET ($4B): T = -1 if the condition holds, else 0
: SET, ( cond -- )  COND 4 LSHIFT $4B OP2 ;
// SETB, ( cond -- ) SETB ($4B): T = 1 if the condition holds, else 0
: SETB, ( cond -- )  COND 4 LSHIFT 1 OR $4B OP2 ;

// ================================================================ T and a register
// RM: ( op "name" -- ) an instruction of T and a register (MOVR, ADDR, ...) named name:
// ( dst src -- ), one of them T
: RM: ( op "name" -- )  CREATE C,
    DOES> C@ >R
    OVER T = IF NIP REG $40 OR
    ELSE DUP T <> ABORT" asm: one of them must be T" DROP REG THEN
    R> OP2 ;
// MOVR, ( dst src -- ) MOVR ($4C): dst = src; one of them T
$4C RM: MOVR,
// ADDR, ( dst src -- ) ADDR ($50): dst = dst + src; one of them T
$50 RM: ADDR,
// ADCR, ( dst src -- ) ADCR ($51): dst = dst + src + C; one of them T
$51 RM: ADCR,
// SUBR, ( dst src -- ) SUBR ($52): dst = dst - src; one of them T
$52 RM: SUBR,
// SBCR, ( dst src -- ) SBCR ($53): dst = dst - src - (1 - C); one of them T
$53 RM: SBCR,
// ANDR, ( dst src -- ) ANDR ($54): dst = dst & src; one of them T
$54 RM: ANDR,
// ORR, ( dst src -- ) ORR ($55): dst = dst | src; one of them T
$55 RM: ORR,
// XORR, ( dst src -- ) XORR ($56): dst = dst ^ src; one of them T
$56 RM: XORR,
// CMPR, ( dst src -- ) CMPR ($57): the flags of dst - src, nothing written; one of them T
$57 RM: CMPR,
// STEP: ( b1 "name" -- ) INCR .. DECWR ($44) named name: ( reg -- )
: STEP: ( b1 "name" -- )  CREATE C,  DOES> C@ SWAP REG OR $44 OP2 ;
// INCR, ( reg -- ) INCR ($44): reg = reg + 1
$00 STEP: INCR,
// INCWR, ( reg -- ) INCWR ($44): reg = reg + 4
$40 STEP: INCWR,
// DECR, ( reg -- ) DECR ($44): reg = reg - 1
$80 STEP: DECR,
// DECWR, ( reg -- ) DECWR ($44): reg = reg - 4
$C0 STEP: DECWR,
// ADDI2, ( reg n -- ) ADDI2 ($8A): reg = reg + n (-128 .. 127; not PC)
: ADDI2, ( reg n -- )  IMM8 SWAP REG DUP $27 = ABORT" asm: not PC" $8A OP3 ;
// CMPI2, ( reg n -- ) CMPI2 ($8A): the flags of reg - n (-128 .. 127; not PC)
: CMPI2, ( reg n -- )  IMM8 SWAP REG DUP $27 = ABORT" asm: not PC" $40 OR $8A OP3 ;
// SET2, ( reg cond -- ) SET2 ($8B): reg = -1 if the condition holds, else 0
: SET2, ( reg cond -- )  COND 4 LSHIFT SWAP FREG $8B OP3 ;
// SETB2, ( reg cond -- ) SETB2 ($8B): reg = 1 if the condition holds, else 0
: SETB2, ( reg cond -- )  COND 4 LSHIFT 1 OR SWAP FREG $8B OP3 ;
// MOV2, ( dst src -- ) MOV2 ($8C): dst = src, any two registers
: MOV2, ( dst src -- )  REG SWAP REG $8C OP3 ;
// MOVI2, ( dst n -- ) MOVI2 ($8C): dst = n (-128 .. 127)
: MOVI2, ( dst n -- )  IMM8 SWAP REG $80 OR $8C OP3 ;
// UN: ( opx "name" -- ) ABS, CLZ, PCNT, RBIT ($89) named name: ( dst src -- ), r0 ..
// r31, T, S, R, L
: UN: ( opx "name" -- )  CREATE C,  DOES> C@ >R FREG SWAP FREG R> OR $89 OP3 ;
// ABS, ( dst src -- ) ABS ($89): dst = |src|
$00 UN: ABS,
// CLZ, ( dst src -- ) CLZ ($89): dst = the leading 0 bits of src
$40 UN: CLZ,
// PCNT, ( dst src -- ) PCNT ($89): dst = the 1 bits of src
$80 UN: PCNT,
// RBIT, ( dst src -- ) RBIT ($89): dst = src with its bits reversed
$C0 UN: RBIT,

// ================================================================ two and three registers
// ALU2: ( op "name" -- ) dst = dst op src ($90 .. $97) named name: ( dst src -- ), at
// most one register of stage 3
: ALU2: ( op "name" -- )  CREATE C,  DOES> C@ >R ?ONE-S3 REG SWAP REG R> OP3 ;
// FR2: ( op "name" -- ) a shift or MIN / MAX of two registers ($98 .. $A3) named name:
// ( dst src -- ), r0 .. r31, T, S, R, L
: FR2: ( op "name" -- )  CREATE C,  DOES> C@ >R FREG SWAP FREG R> OP3 ;
// ALU3: ( op "name" -- ) dst = src1 op src2 ($D0 .. $D7) named name: ( dst src1 src2
// -- ), at most one source of stage 3
: ALU3: ( op "name" -- )  CREATE C,
    DOES> C@ >R ?ONE-S3 REG ROT REG ROT REG SWAP R> OP4 ;
// FR3: ( op "name" -- ) the word name, a shift or MIN / MAX of three registers
// ($D8 .. $E3): ( dst src1 src2 -- ), r0 .. r31, T, S, R, L
: FR3: ( op "name" -- )  CREATE C,
    DOES> C@ >R FREG ROT FREG ROT FREG SWAP R> OP4 ;
// ADD2, ( dst src -- ) ADD2 ($90): dst = dst + src
$90 ALU2: ADD2,
// ADC2, ( dst src -- ) ADC2 ($91): dst = dst + C + src
$91 ALU2: ADC2,
// SUB2, ( dst src -- ) SUB2 ($92): dst = dst - src
$92 ALU2: SUB2,
// SBC2, ( dst src -- ) SBC2 ($93): dst = dst - borrow - src
$93 ALU2: SBC2,
// AND2, ( dst src -- ) AND2 ($94): dst = dst & src
$94 ALU2: AND2,
// OR2, ( dst src -- ) OR2 ($95): dst = dst | src
$95 ALU2: OR2,
// XOR2, ( dst src -- ) XOR2 ($96): dst = dst ^ src
$96 ALU2: XOR2,
// CMP2, ( dst src -- ) CMP2 ($97): the flags of dst - src, nothing written
$97 ALU2: CMP2,
// LSL2, ( dst src -- ) LSL2 ($98): dst = dst << src[4:0]
$98 FR2: LSL2,
// LSR2, ( dst src -- ) LSR2 ($99): dst = dst >> (0s in) src[4:0]
$99 FR2: LSR2,
// ASR2, ( dst src -- ) ASR2 ($9A): dst = dst >> (the sign kept) src[4:0]
$9A FR2: ASR2,
// ROL2, ( dst src -- ) ROL2 ($9B): dst = dst rotated left by src[4:0]
$9B FR2: ROL2,
// ROR2, ( dst src -- ) ROR2 ($9C): dst = dst rotated right by src[4:0]
$9C FR2: ROR2,
// MIN2, ( dst src -- ) MIN2 ($A0): dst = the smaller, signed of dst, src
$A0 FR2: MIN2,
// MAX2, ( dst src -- ) MAX2 ($A1): dst = the larger, signed of dst, src
$A1 FR2: MAX2,
// MINU2, ( dst src -- ) MINU2 ($A2): dst = the smaller, unsigned of dst, src
$A2 FR2: MINU2,
// MAXU2, ( dst src -- ) MAXU2 ($A3): dst = the larger, unsigned of dst, src
$A3 FR2: MAXU2,
// ADD3, ( dst src1 src2 -- ) ADD3 ($D0): dst = src1 + src2
$D0 ALU3: ADD3,
// ADC3, ( dst src1 src2 -- ) ADC3 ($D1): dst = src1 + C + src2
$D1 ALU3: ADC3,
// SUB3, ( dst src1 src2 -- ) SUB3 ($D2): dst = src1 - src2
$D2 ALU3: SUB3,
// SBC3, ( dst src1 src2 -- ) SBC3 ($D3): dst = src1 - borrow - src2
$D3 ALU3: SBC3,
// AND3, ( dst src1 src2 -- ) AND3 ($D4): dst = src1 & src2
$D4 ALU3: AND3,
// OR3, ( dst src1 src2 -- ) OR3 ($D5): dst = src1 | src2
$D5 ALU3: OR3,
// XOR3, ( dst src1 src2 -- ) XOR3 ($D6): dst = src1 ^ src2
$D6 ALU3: XOR3,
// CMP3, ( dst src1 src2 -- ) CMP3 ($D7): the flags of src1 - src2, and dst = them (bits 3..0 V N Z C)
$D7 ALU3: CMP3,
// LSL3, ( dst src1 src2 -- ) LSL3 ($D8): dst = src1 << src2[4:0]
$D8 FR3: LSL3,
// LSR3, ( dst src1 src2 -- ) LSR3 ($D9): dst = src1 >> (0s in) src2[4:0]
$D9 FR3: LSR3,
// ASR3, ( dst src1 src2 -- ) ASR3 ($DA): dst = src1 >> (the sign kept) src2[4:0]
$DA FR3: ASR3,
// ROL3, ( dst src1 src2 -- ) ROL3 ($DB): dst = src1 rotated left by src2[4:0]
$DB FR3: ROL3,
// ROR3, ( dst src1 src2 -- ) ROR3 ($DC): dst = src1 rotated right by src2[4:0]
$DC FR3: ROR3,
// MIN3, ( dst src1 src2 -- ) MIN3 ($E0): dst = the smaller, signed of src1, src2
$E0 FR3: MIN3,
// MAX3, ( dst src1 src2 -- ) MAX3 ($E1): dst = the larger, signed of src1, src2
$E1 FR3: MAX3,
// MINU3, ( dst src1 src2 -- ) MINU3 ($E2): dst = the smaller, unsigned of src1, src2
$E2 FR3: MINU3,
// MAXU3, ( dst src1 src2 -- ) MAXU3 ($E3): dst = the larger, unsigned of src1, src2
$E3 FR3: MAXU3,

// ================================================================ loads and stores
// LD: ( op size sign "name" -- ) LDR, STR ($84, $85) named name: ( data addr -- )
: LD: ( op size sign "name" -- )  CREATE ROT C, SWAP C, C,
    DOES> >R AREG R@ 2 + C@ OR  SWAP FREG R@ 1+ C@ OR  R> C@ OP3 ;
// LDRB, ( data addr -- ) LDRB ($84): data = the byte at addr
$84 $00 $00 LD: LDRB,
// LDRSB, ( data addr -- ) LDRSB ($84): data = the byte at addr, sign-extended
$84 $00 $80 LD: LDRSB,
// LDRH, ( data addr -- ) LDRH ($84): data = the halfword at addr
$84 $40 $00 LD: LDRH,
// LDRSH, ( data addr -- ) LDRSH ($84): data = the halfword at addr, sign-extended
$84 $40 $80 LD: LDRSH,
// LDR, ( data addr -- ) LDR ($84): data = the word at addr
$84 $80 $00 LD: LDR,
// STRB, ( data addr -- ) STRB ($85): the byte at addr = data
$85 $00 $00 LD: STRB,
// STRH, ( data addr -- ) STRH ($85): the halfword at addr = data
$85 $40 $00 LD: STRH,
// STR, ( data addr -- ) STR ($85): the word at addr = data
$85 $80 $00 LD: STR,
// OFF3 ( -- a ) LD3:'s offset: a register's selector or the 8-bit constant
VARIABLE OFF3
// IMM3 ( -- a ) LD3:'s byte 2 bit 6: $40 the offset a constant, 0 a register
VARIABLE IMM3
// OFFSET ( off -- ) the offset of LDR3, STR3 into OFF3, IMM3: a register (not PC) or a
// constant -128 .. 127
: OFFSET ( off -- )
    DUP REG? IF REG DUP $27 = ABORT" asm: PC as an offset" 0
    ELSE IMM8 $40 THEN  IMM3 ! OFF3 ! ;
// LD3: ( op size sign "name" -- ) LDR3, STR3 ($C4, $C5) named name: ( data base off
// -- ), off a register or a constant -128 .. 127
: LD3: ( op size sign "name" -- )  CREATE ROT C, SWAP C, C,
    DOES> >R OFFSET REG
    IMM3 @ 0= IF DUP S3? OFF3 @ S3? AND ABORT" asm: two registers of stage 3" THEN
    R@ C@ $C5 =  IMM3 @ 0= AND  OVER $24 < AND  OFF3 @ $24 < AND
    ABORT" asm: STR3 of three registers of the file"
    R@ 2 + C@ OR IMM3 @ OR  SWAP FREG R@ 1+ C@ OR  OFF3 @ -ROT  R> C@ OP4 ;
// LDRB3, ( data base off -- ) LDRB3 ($C4): data = the byte at base + off
$C4 $00 $00 LD3: LDRB3,
// LDRSB3, ( data base off -- ) LDRSB3 ($C4): data = the byte at base + off, sign-extended
$C4 $00 $80 LD3: LDRSB3,
// LDRH3, ( data base off -- ) LDRH3 ($C4): data = the halfword at base + off
$C4 $40 $00 LD3: LDRH3,
// LDRSH3, ( data base off -- ) LDRSH3 ($C4): data = the halfword at base + off, sign-extended
$C4 $40 $80 LD3: LDRSH3,
// LDR3, ( data base off -- ) LDR3 ($C4): data = the word at base + off
$C4 $80 $00 LD3: LDR3,
// STRB3, ( data base off -- ) STRB3 ($C5): the byte at base + off = data
$C5 $00 $00 LD3: STRB3,
// STRH3, ( data base off -- ) STRH3 ($C5): the halfword at base + off = data
$C5 $40 $00 LD3: STRH3,
// STR3, ( data base off -- ) STR3 ($C5): the word at base + off = data
$C5 $80 $00 LD3: STR3,
// LDA, ( reg x -- ) reg (r0 .. r31) = x, any 32-bit value: MOVI2, or else DUP, LIT,
// MOVR, DROP,: T and the stacks are as they were
: LDA, ( reg x -- )
    OVER REG 32 < 0= ABORT" asm: LDA, takes r0 .. r31"
    DUP 8 FITS? IF MOVI2, EXIT THEN
    DUP, LIT, T MOVR, DROP, ;

// ================================================================ jumps and branches
// (JUMP) ( a op n -- ) a call or a jump of n bytes (opcode op) to a
: (JUMP) ( a op n -- )
    ROT OVER REL  OVER 1- 8 * ?FITS  SWAP ROOM  SWAP >B INS, ;
// JSRS, ( a -- ) JSRS ($42): a call of a (-128 .. 127 from the next instruction)
: JSRS, ( a -- )  $42 2 (JUMP) ;
// JSR, ( a -- ) JSR ($82): a call of a (+-32 KB)
: JSR, ( a -- )  $82 3 (JUMP) ;
// JSRL, ( a -- ) JSRL ($C2): a call of a (+-8 MB)
: JSRL, ( a -- )  $C2 4 (JUMP) ;
// JMPS, ( a -- ) JMPS ($43): a jump to a (-128 .. 127)
: JMPS, ( a -- )  $43 2 (JUMP) ;
// JMP, ( a -- ) JMP ($83): a jump to a (+-32 KB)
: JMP, ( a -- )  $83 3 (JUMP) ;
// JMPL, ( a -- ) JMPL ($C3): a jump to a (+-8 MB)
: JMPL, ( a -- )  $C3 4 (JUMP) ;
// (SHORT) ( a op -- ) JSRS / JSR / JSRL (op $42), or JMPS / JMP / JMPL (op $43): the
// shortest that reaches a
: (SHORT) ( a op -- )
    OVER 2 REL 8 FITS? IF 2 (JUMP) EXIT THEN
    OVER 3 REL 16 FITS? IF $40 + 3 (JUMP) EXIT THEN
    $80 + 4 (JUMP) ;
// CALL, ( a -- ) a call of a, the shortest that reaches (a word: ' name CALL,)
: CALL, ( a -- )  $42 (SHORT) ;
// GOTO, ( a -- ) a jump to a, the shortest that reaches
: GOTO, ( a -- )  $43 (SHORT) ;
// (BR) ( cond a n -- ) CBR (n 3) or CBRL (n 4) to a
: (BR) ( cond a n -- )
    SWAP OVER REL  OVER 2 - 8 * 4 + ?FITS      ( cond n off )
    ROT COND 4 LSHIFT OVER 15 AND OR  SWAP 4 RSHIFT SWAP >B   ( n bytes1-3 )
    OVER ROOM  SWAP 4 = IF $C1 ELSE $81 THEN >B INS, ;
// CBR, ( cond a -- ) CBR ($81): to a if the condition holds (-2048 .. 2047)
: CBR, ( cond a -- )  3 (BR) ;
// CBRL, ( cond a -- ) CBRL ($C1): to a if the condition holds (+-512 KB)
: CBRL, ( cond a -- )  4 (BR) ;
// BR, ( cond a -- ) CBR, or CBRL, when CBR, does not reach
: BR, ( cond a -- )  DUP 3 REL 12 FITS? IF 3 ELSE 4 THEN (BR) ;
// (LOCAL) ( x a op -- ) an instruction with a target in its own line (CJMPL, UNEXT):
// byte 1 = x << 4 + a's offset in the line
: (LOCAL) ( x a op -- )
    >R DUP 15 AND ROT 4 LSHIFT OR R> >B        ( a x )
    CUT 0= IF LINE, THEN
    SWAP HERE XOR -16 AND ABORT" asm: not in this line"  INS, ;
// CJMPL, ( cond a -- ) CJMPL ($41): to a, in the same line, if the condition holds
: CJMPL, ( cond a -- )  SWAP COND SWAP $41 (LOCAL) ;
// UNEXT, ( a -- ) UNEXT ($48): R <> 0: R = R - 1, to a in the same line; else drop R
: UNEXT, ( a -- )  0 SWAP $48 (LOCAL) ;
// NEXT2, ( reg a -- ) NEXT2 ($88): reg <> 0: reg = reg - 1, to a (-128 .. 127); else for
// R drop R
: NEXT2, ( reg a -- )  3 REL 8 ?FITS SWAP FREG  3 ROOM $88 OP3 ;
// NEXT3, ( reg a -- ) NEXT3 ($C8): NEXT2, with a 16-bit offset
: NEXT3, ( reg a -- )  4 REL 16 ?FITS DUP 8 RSHIFT SWAP ROT FREG  4 ROOM $C8 OP4 ;
// NEXT, ( reg a -- ) NEXT2, or NEXT3, when NEXT2, does not reach
: NEXT, ( reg a -- )  DUP 3 REL 8 FITS? IF NEXT2, ELSE NEXT3, THEN ;

// ================================================================ structured control
// IF, .. ELSE, .. THEN, and BEGIN, .. UNTIL, / AGAIN, / WHILE, .. REPEAT,, as FORTH's
// (the addresses on the stack while assembling). IF, WHILE, UNTIL, take the condition
// that goes on into the body or out of the loop: NE IF, runs its part when Z = 0. A
// forward branch is a CBRL (it reaches anywhere), THEN, fills in its offset.

// IF, ( cond -- a ) the part up to ELSE, or THEN, runs when the condition holds (a
// CBRL with the opposite condition)
: IF, ( cond -- a )  NOT-COND 4 LSHIFT  4 ROOM HERE SWAP  0 0 ROT $C1 OP4 ;
// AHEAD, ( -- a ) a jump forward, to THEN, (CBRL A)
: AHEAD, ( -- a )  4 ROOM HERE  0 0 $E0 $C1 OP4 ;
// RESOLVE ( a1 a2 -- ) the CBRL at a1 goes to a2
: RESOLVE ( a1 a2 -- )
    OVER 4 + - 20 ?FITS                 ( a1 off )
    2DUP 15 AND SWAP 1+ DUP C@ $F0 AND ROT OR SWAP C!
    4 RSHIFT SWAP 2 + 2DUP C! SWAP 8 RSHIFT SWAP 1+ C! ;
// THEN, ( a -- ) the IF, or ELSE, at a goes here
: THEN, ( a -- )  HERE RESOLVE ;
// ELSE, ( a1 -- a2 ) the IF, at a1 goes here, after a jump over the part to THEN,
: ELSE, ( a1 -- a2 )  AHEAD, SWAP THEN, ;
// BEGIN, ( -- a ) where UNTIL, AGAIN, REPEAT, go back to
: BEGIN, ( -- a )  HERE ;
// UNTIL, ( a cond -- ) back to a while the condition does not hold (out when it holds)
: UNTIL, ( a cond -- )  NOT-COND SWAP BR, ;
// AGAIN, ( a -- ) back to a (a jump)
: AGAIN, ( a -- )  GOTO, ;
// WHILE, ( a1 cond -- a2 a1 ) on to the part up to REPEAT, while the condition holds
: WHILE, ( a1 cond -- a2 a1 )  IF, SWAP ;
// REPEAT, ( a2 a1 -- ) back to a1 (BEGIN,); the WHILE, at a2 comes out here
: REPEAT, ( a2 a1 -- )  AGAIN, THEN, ;

// ================================================================ code words
// CODE-XT ( -- a ) the xt of the word CODE is making
VARIABLE CODE-XT
// CODE-DEPTH ( -- a ) the stack's depth at CODE: END-CODE checks it
VARIABLE CODE-DEPTH
// CODE-CELL ( -- a ) the header cell of the word CODE is making
: CODE-CELL ( -- a )  CODE-XT @ 4 - ;
// ASM] ( -- ) the end of [ASM: back to compiling, ASSEMBLER out of the search order
: ASM] ( -- )  PREVIOUS ] ;
// END-CODE ( -- ) the end of CODE: the word can be found now (it is not changed: end it
// with RET, or a jump)
: END-CODE ( -- )
    DEPTH CODE-DEPTH @ <> ABORT" asm: the stack changed (IF, without THEN,?)"
    CODE-CELL @ 4 INVERT AND CODE-CELL !  PREVIOUS ;
// END-INLINE ( -- ) END-CODE with a RET, after the code, and the word inlined: a
// caller gets a copy of its code (1 .. 15 bytes, no calls and no branches out of it)
: END-INLINE ( -- )
    HERE CODE-XT @ -  DUP 16 < 0= ABORT" asm: more than 15 bytes to inline"
    RET,  23 LSHIFT CODE-CELL @ $07800000 INVERT AND OR CODE-CELL !  END-CODE ;

FORTH-WORDLIST SET-CURRENT              // CODE and [ASM into FORTH, ASSEMBLER still searched
// CODE ( "name" -- ) a word written in flo32 code: its code starts at a line, ASSEMBLER
// first in the search order, until END-CODE or END-INLINE
: CODE ( "name" -- )
    PARSE-NAME HEADER  HERE CODE-XT !
    CODE-CELL @ 4 OR CODE-CELL !        // hidden until END-CODE
    DEPTH CODE-DEPTH !  ALSO ASSEMBLER ;
// [ASM ( -- ) in a colon definition: flo32 code up to ASM] (interpreting, ASSEMBLER
// first in the search order)
: [ASM ( -- )  POSTPONE [ ALSO ASSEMBLER ; IMMEDIATE

PREVIOUS                                // the search order as COLD made it for editor.fs
