# flo32 toolchain

An assembler, a librarian, a linker, a boot image maker and an SD card reader for the flo32, written in C#
(.NET 10, Visual Studio 2026). The instruction set they know is the one in
`cpu/isa.md`.

| tool     | project             | does |
|----------|---------------------|------|
| `flo32as` | `src/Flo32.Assembler` | assembles a source file (`.s`) into an object module (`.o`) |
| `flo32ar` | `src/Flo32.Librarian` | collects object modules into a library (`.lib`) |
| `flo32ld` | `src/Flo32.Linker`    | links object modules and libraries into a memory image, e.g. the `$readmemh` file for the block RAM |
| `flo32img` | `src/Flo32.Image`    | puts the header in front of a program the boot loader loads (`computer/boot.s`) |
| `flo32card` | `src/Flo32.Card`    | reads the SD card on the PC: lists its files, copies them, makes a backup, puts a backup onto a card |
|          | `src/Flo32.Core`      | shared: the instruction set table, the relocations, the object and library formats, the boot image |
|          | `tests/Flo32.Tests`   | xUnit tests of all five |

The flow is the same as with cc65's `ca65`, `ar65` and `ld65` in the 6502 book:

    flo32as -o build/main.o main.s
    flo32as -o build/udiv.o udiv.s
    flo32ar a build/math.lib build/udiv.o
    flo32ld -C flo32.cfg -o build/boot.hex -m build/boot.map build/main.o build/math.lib

`examples/hello` is a complete example with its `Makefile.txt`.

## Building

In Visual Studio 2026: open `Flo32.Toolchain.slnx`, build, and run the tests in the
Test Explorer. To debug a tool, set its project as the startup project and give it
arguments under *Debug > Properties*.

From the MinGW shell:

    make build      # dotnet build
    make test       # dotnet test
    make publish    # flo32as, flo32ar, flo32ld, flo32img, flo32card (.exe) into bin/
    make example    # publish, then build examples/hello

## The assembler: flo32as

    flo32as [-o file.o] [-l file.lst] [--loops] [-I dir] [-D name[=value]] source.s

Errors come as `file(line,col): error AS: message`, which Visual Studio and
MSBuild understand.

### Source lines

    label:  MNEMONIC operand, operand     ; comment
    name = expression

- Mnemonics, directives, register and condition names are case-insensitive;
  labels and symbols are not.
- A label that starts with `@` is local: it belongs to the global label before
  it, so `@loop` can be used again after the next global label.
- Numbers: `123`, `$7F`, `0x7F`, `%1010`, `0b1010`, `'A'` (with `\n \t \0 \\ \' \xHH`).
  Write the modulo operator with spaces (`a % b`), so `%101` stays binary.
- Expressions use C's operators and precedence: `+ - * / % & | ^ ~ ! << >> == !=
  < > <= >= && ||` and parentheses. `*` alone is the address of the statement.
- An address is only known after linking, so with addresses only `+` and `-` of a
  constant, and the difference of two labels in the same segment, are allowed.

### Instructions

All the opcodes of `cpu/isa.md`, with the syntax given there:

    NOP RET DUP DROP SWAP OVER DIP NIP TUCK DRIP PUSH POP PUSHS POPS ROT DROT
    SKIP        go on at the start of the next line; what follows it in the line is
                reached by a jump only
    ADD ADC SUB SBC CSUB DIVS MUL SMUL AND OR XOR INV NEG MULS CMP EXEC
    CLRE SETE RTI           E = 0 / E = 1 / RET and E = 1 (interrupts)
    CLRC SETC CLRZ SETZ     clear / set one flag (EXT 0x7F, 2 bytes; I has none)
    CLRN SETN CLRV SETV
    INTR n      EXC n       interrupt / exception n (0..255): a call to VEC + 4n;
                            R = the next instruction (INTR) or the EXC itself
    ASL ASR LSL LSR ROL ROR ROLC RORC
    INC DEC INCW DECW
    ENTER n  ENTER2 n  ENTER3 n     a stack frame: push FP on the return stack, FP =
                                    RSP, RSP -= 4n (n words, unsigned: 8 / 16 / 24 bits)
    LEAVE                           RSP = FP, pop FP
    INCR reg    DECR reg    INCWR reg    DECWR reg      (any register, by 1 / 4)
    LIT8 n      LIT16 n      LIT24 n
    CJMPL cond, label-or-offset
    CBR cond, label-or-offset           CBRL cond, label-or-offset
    UNEXT label-or-offset   if R != 0: R -= 1, jump within the line; else drop R
    NEXT2 reg, label-or-offset          NEXT3 reg, label-or-offset
                            if reg != 0: reg -= 1, branch (8 / 16-bit offset);
                            else for R drop R (reg: r0..r31 T S R L)
    JSRS label-or-offset    JSR label-or-offset     JSRL label-or-offset
    JMPS label-or-offset    JMP label-or-offset     JMPL label-or-offset
                            (a jump: the call's opcode + 1, the same offset)
    MOVR dst, src           ADDR dst, src           ADCR dst, src
    SUBR dst, src           SBCR dst, src           ANDR dst, src
    ORR dst, src            XORR dst, src           CMPR dst, src
                                                    (one of them is T)
    LDR LDRH LDRSH LDRB LDRSB reg, addr     load a word / halfword / byte from the
                            address in register addr (S: sign-extended)
    STR STRH STRB reg, addr store a word / halfword / byte
                            (reg: r0..r31 T S R L; addr: those, PC, PSP, RSP, iPSP, iRSP, FP)
    LDR3 LDRH3 LDRSH3 LDRB3 LDRSB3 reg, base, offset    load from base + offset
    STR3 STRH3 STRB3 reg, base, offset                  store to base + offset
                            (offset: a register, not PC, or a constant -$80..$7F;
                            at most one of base and offset of PSP RSP FP TMPL TMPH
                            ST HLIM; STR3: not all three of r0..r31 T S R L)
    MOV2 dst, src           dst = src, any two registers, no flags
    MOVI2 dst, imm8         dst = imm8 (a constant, -$80..$7F), no flags
    ADD2 dst, src           dst = dst + src, any two registers (at most one of
                            PSP RSP FP TMPL TMPH ST HLIM)
    ADC2 SUB2 SBC2 AND2 OR2 XOR2 CMP2 dst, src      as ADD2: dst = dst op src
                            (CMP2: only the flags of dst - src)
    ADD3 ADC3 SUB3 SBC3 AND3 OR3 XOR3 CMP3 dst, src1, src2
                            dst = src1 op src2, any three registers (at most one
                            source of PSP RSP FP TMPL TMPH ST HLIM);
                            CMP3: dst = the flags {V, N, Z, C} of src1 - src2,
                            not into PC
    CAR CDR RPLACA RPLACD   LISP: the car / cdr of the cons in T (tag 01: at T - 1,
                            T + 3); RPLACA / RPLACD store S there
    CONS                    ( car cdr -- cell ): a cell at L, L += 8; traps to the
                            GC vector when L > HLIM
    TADD TSUB               ADD / SUB for fixnums: V also if a tag is not 00
    LPUSH LPOP              the Lisp stack (LSP): push T, then DROP / DUP, then pop
                            into T; exceptions 12, 13 at LSPL, LSPH
    LSLI LSRI ASRI ROLI RORI n      T shifted / rotated by a constant n, 0..31
    TTAG mask, value        Z = ((T & mask) == value), constants 0..$FF
    WAIT                    wait until a device asks for an interrupt
    PUSHF       POPF        push R, R = ST (the flags and I) / ST = R, pop R
    SET cond    SETB cond   T = -1 / 1 if the condition holds, else 0
    SET2 reg, cond          SETB2 reg, cond     the same into reg (TZ: reg == 0)
    ADDI2 reg, imm8         CMPI2 reg, imm8     reg + a constant -$80..$7F / its
                            flags (reg: any register but PC)
    ABS CLZ PCNT RBIT [dst[, src]]   |src|, its leading 0 bits, its 1 bits, its bits
                            reversed; one register: dst = src; none: T
    LSL2 LSR2 ASR2 ROL2 ROR2 dst, cnt           dst shifted by cnt[4:0]
    LSL3 LSR3 ASR3 ROL3 ROR3 dst, src, cnt      dst = src shifted by cnt[4:0]
    MIN2 MAX2 MINU2 MAXU2 dst, src              dst = min / max (signed / unsigned)
    MIN3 MAX3 MINU3 MAXU3 dst, src1, src2       of dst and src / of src1 and src2
                            (SET2, ABS .. RBIT, the shifts by a register and MIN ..
                            MAXU: r0..r31 T S R L only)

Conditions: `EQ NE CS/HS CC/LO MI PL VS VC HI LS GE LT GT LE A TZ`.
Registers for MOVR, ADDR .. CMPR, ADD2 .. CMP2 and ADD3 .. CMP3: `r0`..`r31`, `T S R L PSP RSP FP PC TMPL TMPH ST HLIM VEC LSP LSPL LSPH PSPL PSPH RSPL RSPH iPSP iRSP iPSPL iPSPH iRSPL iRSPH` (ST: the flags, bits 3..0 = V N Z C, bit 4
E, the interrupts enabled, bit 5 I, in an interrupt; HLIM: the heap limit of CONS;
VEC: the vector table, 1 KB aligned; LSP: the Lisp stack pointer, LSPL LSPH its limits;
PSPL .. RSPH: the limits of the stacks, bit 0 =
the check on; the i-names: the interrupts' stacks and limits, swapped with the
program's while I = 1). The selectors: FP 0x26, LSP LSPL LSPH 0x2D .. 0x2F, PSP 0x30, RSP 0x32, PSPL .. RSPH 0x34
.. 0x37, iPSP 0x38, iRSP 0x3A, iPSPL .. iRSPH 0x3C .. 0x3F (`../cpu/isa.md`, MOVR).
The rule "at most one of" counts all registers of stage 3 (PSP RSP FP TMPL TMPH ST
HLIM VEC LSP LSPL LSPH PSPL PSPH RSPL RSPH and the i-names). EXEC was called EXC before; EXC is now the exception.

For a branch or call, a label is turned into the offset from the next
instruction (for CJMPL and UNEXT: the label's offset in the line); a plain number is put
into the field as it is.

Pseudo-instructions, which pick their length:

| write          | becomes |
|----------------|---------|
| `LIT n`        | the shortest of LIT8, LIT16, LIT24; LIT24 for an address |
| `CALL label`   | the shortest of JSRS, JSR, JSRL; JSRL for a label in another segment or module |
| `B cond, label`| CBR, or CBRL when CBR does not reach |
| `GOTO label`   | the shortest of JMPS, JMP, JMPL (a tail call: `CALL x` + `RET` = `GOTO x`) |
| `NEXT reg, label` | NEXT2, or NEXT3 when NEXT2 does not reach |
| `LEA label`    | `LIT24 offset` + `ADDR T, PC`: T = the address of the label, PC-relative (6 bytes) |

`LEA` is there because the block RAM is at `$F0000000`: its addresses do not fit
in the 24 signed bits of a LIT. `LIT label` for a label in the block RAM is a link
error that says so.

### The 16-byte line rule

Fetch reads 16-byte lines: an instruction that runs over the end of its line is cut off
(the missing bytes read as 0), and the next one starts at the next line. The
assembler builds every instruction in a 4-byte buffer. When it would cross the line's end:

- its bytes past the end are all 0: they are left out (since 2026-12-23), e.g. `LIT16 5`
  at offset 14 is `80 05`, and `CBR A, x` when x is less than 16 bytes past that line's end;
- else the assembler pads to the line's end in front of it with a SKIP (0x3C) and 0s, so
  fetch goes straight on at the next line (1 tick, where NOPs cost a tick per byte).

This holds for every opcode, only the bytes count. An address the linker fills in is not
known yet, so such an instruction is always padded. LEA (LIT24, ADDR) and a LIT beyond 24
bits (LIT24, LITH) are two instructions, each with its own line rule. What a branch's bytes
are depends on the layout and the other way round: the layout is repeated until nothing
moves. Code made this way needs a CPU of 2026-12-23 or later.

A label in front of such an
instruction gets the address after the padding. A `.align` right after an
instruction (with no fill byte given) puts a SKIP at the start of its padding, and at
each line start in it, wherever the padding reaches that line's end.

A `SKIP` written in the source is an ordinary 1-byte instruction: the next statement
follows it in the same line. Its two uses (isa.md, SKIP):

1. make a loop start at a line, so it fits in one line and can end with `UNEXT`
   (`SKIP` in front of the loop does what `.align 16` does there);
2. jump over code without a branch: the code after the `SKIP` in its line is not run
   through, but a jump to a label in it still gets there.

Every segment starts on a 16-byte boundary, so the lines the
assembler sees are the lines in memory.

The listing (`-l`) shows the padding put in, as `+n` before the bytes.

### Loops that cross a line: --loops

`flo32as --loops` lists the loops that take up more 16-byte lines than they would if they
began at the start of a line:

    forth.s(1023): loop: 8 bytes in 2 lines, 1 would do; starts at offset 13, .align 16 adds 3 bytes (jump back: line 1025)

It only reports: the object file is the same with and without it. The place named is the
loop's label, where the `.align 16` (or a `SKIP`) would go. It moves what follows, so run the
report again after each change.

A line less gains little by itself: fetch keeps 16 lines (`cpu/stage1/fetch.v`), so once a
loop's lines are in, crossing from one to the next costs no tick. What it saves is one line
to read when the loop starts, and 1 tick a pass where a SKIP in the loop goes away. The real
gain is that a loop in one line can end with `UNEXT` (the counter in R): fetch predicts it,
so the jump back costs nothing, where a taken `NEXT` or `B` costs 2 ticks.

- A loop is a jump back of up to 256 bytes: B, NEXT, GOTO and the opcodes they stand for,
  CJMPL, UNEXT; not a call. Several jumps back to one place are one loop, up to the last. A
  jump back that is no loop (to a shared exit, say) is taken for one.
- The bytes include the padding inside the loop as it lies now. The lines it would take are
  counted with the padding it would need there, so 17 bytes can fit in one line.
- A loop that crosses a line but could not do with fewer is not listed.

### Directives

| directive | does |
|-----------|------|
| `.code` `.rodata` `.data` `.bss` | switch to the segment CODE, RODATA, DATA, BSS |
| `.segment "NAME"[, bss]` | switch to any segment (the linker configuration must know it) |
| `.byte` / `.db` | bytes; strings allowed |
| `.half` / `.dh` | 16-bit halfwords, little-endian |
| `.word` / `.dw` | 32-bit words, little-endian; addresses allowed |
| `.ascii "s"` `.asciiz "s"` | a string, without / with a 0 at the end |
| `.res n[, fill]` / `.space` / `.ds` | n bytes (the only thing allowed in BSS) |
| `.align n[, fill]` | to a multiple of n (a power of two) |
| `.incbin "file"` | the bytes of a file |
| `.include "file"` | another source file (looked for next to the source, then `-I`) |
| `.import` / `.extern` `a, b` | symbols another module defines |
| `.export` `a, b` | symbols other modules may use |
| `.global a, b` | export what is defined here, import the rest |
| `name = expr`, `name .equ expr` | a constant (or an alias of an address) |
| `.macro NAME p1, p2` ... `.endmacro` / `.endm` | a macro; `\@` in it is a number unique to each use |
| `.rept n` ... `.endr` | the lines between, n times; `\@` is 0, 1, ... |
| `.if expr` `.elseif expr` `.else` `.endif` | conditional assembly |
| `.ifdef name` `.ifndef name` | ... on whether a symbol is defined so far (or with `-D`) |
| `.error "text"` `.warning "text"` | stop with an error / print a warning |

## The librarian: flo32ar

    flo32ar a lib.lib a.o b.o      add or replace members (makes the library if needed)
    flo32ar d lib.lib a.o          delete members
    flo32ar l lib.lib              list the members
    flo32ar t lib.lib              list the members with their exports and imports
    flo32ar x lib.lib [a.o]        extract members (all if none is named)

## The linker: flo32ld

    flo32ld [-C config] [-o name] [-m map] [-L dir] [-D name=value] files...

Object files are always linked. From a library, only the members that define a
symbol still needed are taken (again and again, until nothing more is needed),
so the order of the files does not matter. Two definitions of one symbol are an
error.

The configuration says where the segments go, in the style of ld65:

    MEMORY {
        BRAM:  start = $F0000000, size = $2000, file = "%O", fill = yes, format = hex;
        SDRAM: start = $00000000, size = $800000;
    }
    SEGMENTS {
        CODE:   load = BRAM, type = ro;
        RODATA: load = BRAM, type = ro;
        DATA:   load = BRAM, type = rw;
        BSS:    load = BRAM, type = bss, define = yes;
        HEAP:   load = SDRAM, type = bss, define = yes;
    }

That is also the built-in configuration, used without `-C` (`flo32ld
--print-config` prints it): everything in the block RAM the processor boots
from, written as the `$readmemh` file for `BRAM_INIT` of `cpu/stage4/membus.v`.

Memory areas: `start`, `size` (also `8K`, `8M`), `file` (`%O` is the `-o` name; an
area without a file is not written), `fill = yes` (write the whole area, not only
up to the last byte used), `fillval`, `format`, `define = yes`.

Formats: `hex`, one 16-byte line per row as 32 hex digits, byte 15 first: what
`bram.v` loads; `hex32`, one word per row; `bin`, raw bytes. Without `format`
the file name decides: `.hex` and `.mem` are `hex`, anything else `bin`.

Segments, placed in the order of the configuration: `load` (the memory area),
`type` (`ro`, `rw`, `bss`), `align` (at least 16, except for BSS), `start` (a fixed
address), `define = yes` (defines `__NAME_START__`, `__NAME_SIZE__` and
`__NAME_END__`, which a program can `.import`).

The map file (`-m`) shows the memory areas, the segments, where each module went
and every global symbol by name and by address.

## The boot image maker: flo32img

    flo32img [-o file.img] [--load addr] [--entry addr] payload.bin
    flo32img --info file.img

The boot loader in the block RAM (`computer/boot.s`) loads an operating system from
the SPI flash, the microSD card or the serial port. `flo32img` makes what it loads: a
header of 32 bytes, then the program, the linker's raw output (`format = bin`, see
`forth/forth.cfg`) padded to a multiple of 4 bytes.

    flo32ld -C forth.cfg -o build/forth.bin -m build/forth.map build/forth.o
    flo32img -o build/forth.img build/forth.bin

| offset | word (little-endian) |
|---|---|
| +0 | `flo32` (`$3233706D`) |
| +4 | load (`--load`, default 0): where the program goes, 1 KB aligned; the loader sets VEC = load, so the program begins with its vector table |
| +8 | size: the program's bytes |
| +12 | entry (`--entry`, default load): where the loader jumps to |
| +16 | the program's words added up, modulo 2^32 |
| +20, +24 | 0 |
| +28 | makes the eight header words add up to 0 |

It refuses what the loader would refuse (load not 1 KB aligned, entry outside the
program, a program that goes past `$780000`, where the screen starts). `--info`
checks an image as the loader does and prints its header. The format is
`src/Flo32.Core/BootImage.cs`.

## The object and library formats

Binary, little-endian, written with `BinaryWriter`; see `ObjectModule.cs` and
`Library.cs`. An object module holds its sections (name, alignment, contents),
its symbols (one for the start of each section, the exports, the imports) and
for each section its relocations: offset, kind, symbol, addend and the source
line, so the linker can say where a field that does not fit came from.

The relocation kinds (`Relocations.cs`) are the fields of the instruction set:
`Abs8/16/32` for data, `Lit8/16/24`, `Rel8/16/24` (JSRS / JSR / JSRL, JMPS / JMP / JMPL), `Cbr12`,
`Cbrl20`, `Cjmpl4` (CJMPL and UNEXT, checked to stay in its line), `Lea24`, and
`Next8`, `Next16` (NEXT2 / NEXT3: the offset in byte 2 / bytes 2, 3).

## When the instruction set grows

New opcodes go into the table in `src/Flo32.Core/Isa.cs`. One that fits an
existing operand form (no operands, a constant, a condition and an offset, a
register move, two or three registers of the register file, a register and an
8-bit constant, a condition) needs nothing else. A new form needs its parsing in
`Assembler.Instruction`, its encoding in `Assembler.EmitInstr`, and, if it can
hold an address, a relocation kind in `Relocations.cs`.

Open: loads and stores are not in `isa.md` yet, so neither are they here.

## The SD card on the PC: flo32card

    flo32card drives                    the drives of the PC, which may be the card
    flo32card info                      the card: its name, its ranges, how full
    flo32card ls [-r] [path]            the files (-r: of all directories)
    flo32card get [-o dir] path ...     files or whole directories onto the PC
    flo32card backup file.zip           everything in use into one file
    flo32card restore file.zip -c 2     a backup onto the card in drive 2: what is on it is lost

Only `restore` writes to a card, all the others open it for reading. The card is found by its
volume block; `-c` names another one: the number of a drive (`drives`), its letter
(`-c E:`), a backup or an image file. `ls`, `get` and `info` work on a backup as on the
card itself: `flo32card get -c card.zip games`.

- Windows lets only an administrator read a whole drive: start the MINGW64 shell with
  *Run as administrator* (`drives` works without, and so does everything on a backup).
- Windows does not know the card's layout and wants to format it (or to initialize the
  disk) when it is put in. **Answer Cancel**: formatting destroys what is on it.
- Paths begin at the root, small and capital letters are the same. Leave the `/` in front
  out: MINGW64 makes a Windows path of `/games`. All of the card: `get .`
- Files that are there already are not written over (`-f`: they are). A character Windows
  does not allow in a name becomes `_`. A source program (kind `app`) comes as the blocks
  it is on the card, 4 KB each, as `RECEIVE` takes them. The time is the board's clock's.

The **backup** is a ZIP file: the volume block, the ranges `BOOT`, `FONTS`, `SYSTEM`,
`SOURCE`, the part of `DIR` and `DATA` in use (deleted files are still in it), as pieces of
4 MB; pieces that are all 0 are left out. `SOURCE` (4 GB) is read to its end, since
nothing says which of its blocks are used, so it takes some minutes. The backup is read
again and checked before it gets its name. A block of the card that cannot be read is 0
in it and is listed in its `card.txt`.

A backup can also be made over the serial port, with the card in the board:
`make -C forth backup ZIP=C:/some/flo32.zip` (`forth/tools/backup.py`). It is the same kind of
file, but leaves out what would take hours, above all the music. Its `card.txt` says which
blocks (`missing:`); `get` refuses a file whose blocks are not there, and `restore` says
so before it asks and leaves these blocks of the card as they are.

**Restore** puts a backup onto the same card or another one, a spare card for example. Its drive must be
given with `-c` (`flo32card drives` lists them). It shows the drive, what is on it now and what
the backup has, checks the backup, and goes on only when the drive's number (or letter, as given) is typed.

- It refuses the disks of the PC, a drive over 2 TB, the drive Windows, the backup or `flo32card` itself is
  on, and a card too small for what is in use. Close what has files open on the card.
- The card may be smaller or larger than the old one: the range `DATA` then ends at its end.
- Blocks that are right already are not written, so a restore that was stopped goes on quickly
  when it is started again. What was written is read again and compared.
- The volume block is written last: a card whose restore did not end is no flo32 card.
- The log of the files gets a new number (in the volume block and in each of its blocks). Were it the
  same, `MOUNT` would go on from an older backup's log into the newer one still on the card.
- `-c` can also be an image file that is there already; then `yes` is typed. The tests use that.

How the files are found: the log, `forth/memory.md`, the SD card; `Volume.cs` does what
`MOUNT` does in `forth/source/file.fb`: a change of the format has to be made in both.
