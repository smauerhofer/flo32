# The memory of the flo32 FORTH machine

After boot the flo32 is a FORTH machine: it waits for words from the serial port and
from the keyboard. Both feed **one** input queue, so `KEY` does not know (and does not
care) where a character came from. `EMIT` writes to the screen and to the serial port.

It runs several FORTH tasks, as polyFORTH does (`tasks.md`): the terminal task
OPERATOR, which runs the interpreter after COLD, and any number of tasks made with
`TASK` / `TERMINAL`. Each task has its own **user area** and its own **two
stacks**; the dictionary, the queues and the devices are shared.

The compiled code is **subroutine threaded, with inlining**: a colon definition is
flo32 code, `JSR` to other words, with the primitives (`DUP`, `DROP`, `+`, ... one
byte each) put in place instead of called.

The numbers are in `memmap.inc`; the kernel and every later program include it.

## Two base registers

| register | value | what |
|---|---|---|
| r30 = GP | `$0077_0080` | the system's variables, `$0077_0000 - $0077_03FF` (`G_...`) |
| r31 = UP | the running task + `$80` | its user area (`U_...`); PAUSE changes it |

With the `$80` bias one `LDR3` / `STR3` (offset -128 .. 127) reaches the first 256
bytes of each. Interrupt handlers use GP only, never UP: they may come while PAUSE
has r31 half way to the next task.

The other registers (`forth.s`):

| registers | what |
|---|---|
| T, S, R | the tops of the two stacks |
| r0 .. r29 | scratch: free in every word, not kept across a call (r13 is the scratch of the macro `LDA`). No register is the interrupt handlers': a handler keeps the flags (`PUSHF` / `POPF`) and every register it uses (`ISAVE` / `IREST`, on the interrupts' parameter stack) |
| r30, r31 | GP, UP |

## The whole map

| address | size | what |
|---|---|---|
| `0000_0000 - 0000_03FF` | 1 KB | the vector table (VEC = 0), the first part of the image |
| `0000_0400 - ...` | ~16..32 KB | the kernel: primitives and the core words, headers and code |
| `HERE - 001F_FFFF` | ~2 MB | **the dictionary** grows up from the end of the kernel |
| `0020_0000 - 0056_FFFF` | 3.5 MB | **the FORTH heap**: `ALLOCATE`, `FREE`, `RESIZE`; the task areas of `TASK` / `TERMINAL` |
| `0057_0000 - 0076_FFFF` | 2 MB | **the Lisp heap**: the CONS heap (L, HLIM), Scheme's two spaces |
| `0077_0000 - 0077_FFFF` | 64 KB | **the system area**: the globals, the queues, OPERATOR's task area and its stacks. Fixed addresses, not in the image; COLD clears and fills it |
| `0078_0000 - 007F_FFFF` | 512 KB | the screen (write-through): text at `0078_0000`, pixels at `0079_0000` |
| `F000_0000 - F000_0FFF` | 4 KB | the boot loader (block RAM) |
| `FFFF_0000 - FFFF_FFFF` | | the I/O, as before (`../computer/README.md`) |

The image is loaded at 0: one contiguous program from the vector table
on, and the dictionary right after it. The fixed part lives at the top of the RAM,
below the screen, where it needs no room in the image (the BSS is not loaded, and
the loader does not clear it). Its address hardly matters: the code reaches it
through GP and UP, and only COLD names `SYSTEM` (`$770000`, one `LIT24`). To move
it, change `SYSTEM` in `memmap.inc`.

## The system area (`0077_0000 - 0077_FFFF`)

| SYSTEM + | size | what |
|---|---|---|
| `0000 - 03FF` | 1 KB | the **globals** (GP): the queues' pointers, the cursor, the facilities, ... |
| `0400 - 07FF` | 1 KB | the **input queue**: a ring of 1024 bytes. The serial port's handler (vector 22) and the keyboard's (vector 26, key codes to characters) put characters in, `KEY` takes them out |
| `0800 - 0BFF` | 1 KB | the serial port's **output queue**: `EMIT` puts in, the handler (TXIE) sends |
| `0C00 - 0FFF` | 1 KB | the drivers' state: the keyboard (shift, caps, dead keys), the screen |
| `1000 - 11FF` | 512 B | free (OPERATOR's user area until 2026-12-15) |
| `1200 - 19FF` | 2 KB | OPERATOR's buffers: TIB, WORD's, HOLD, PAD (below) |
| `1A00 - 1BFF` | 512 B | **OPERATOR's user area** (below; UP = `$0077_1A80`) |
| `1C00 - 1FFF` | 1 KB | free |
| `2000 - 20FF` | 256 B | `LEAVES`: the compiler's LEAVE stack (the `LEAVE`s of the loops being compiled) |
| `2100 - 21FF` | 256 B | `PEEP_TAB`: a byte for bits 11 .. 4 of an xt: whether the compiler's peephole may know the word (`peep_init` at `COLD`) |
| `2200 - 61FF` | 16 KB | `BUFS`: the four block buffers (`BLOCK`), 4 KB each |
| `6200 - 621F` | 32 B | `BTAB`: for each buffer its block (-1: none) and its state (bit 0 changed, 2: a damaged source block) |
| `6220 - 661F` | 1 KB | `CRC_TAB`: the CRC-32 table (`crc_init` at `COLD`) |
| `6620 - 662F` | 16 B | `PINS`: for each buffer the `LOAD`s reading its text (pinned: not taken for another block while not 0) |
| `6630 - 664F` | 32 B | `SNDVARS`: the sound's ring for its banks: +0 its address, +4 its size - 1, +8 head (`SND-PUT`), +12 tail (its handler, vector 18), +16 the samples played as silence (`SND-UNDER`) |
| `6650 - 6A4F` | 1 KB | `SBUF`: the strings of `S"` while interpreting, one behind the other, round and round (`SBUF_AT`): two of up to 341 characters are always there at the same time |
| `6A50 - 6BDF` | 400 B | free for now |
| `6BE0 - 6BFF` | 32 B | `S1VARS`: the second serial port's state: +0 its registers (`$FFFF_0100`), +4 the queue's address, +8 head (the handler), +12 tail (`UART1-KEY`), +16 `UART1-LOST` |
| `6C00 - 6FFF` | 1 KB | `S1Q`: the second serial port's **receive queue**, a ring of 1024 bytes: its handler (vector 24) puts in, `UART1-KEY` takes out |
| `7000 - 73FF` | 1 KB | the **interrupts' return stack** (iRSP, 256 cells; `I_RSTACK`, empty at `I_R0` = `73FC`) |
| `7400 - 75FF` | 512 B | `C16_TAB`: the table of the SD card's CRC16, halfwords with their bytes exchanged (`crc_init` at `COLD`) |
| `7600 - 77FF` | 512 B | free |
| `7800 - 7DFF` | 1.5 KB | the **interrupts' parameter stack** (iPSP, 384 cells; `I_PSTACK`, empty at `I_S0` = `7DFC`) |
| `7E00 - 7FFF` | 512 B | free |
| `8000 - BBFF` | 15 KB | OPERATOR's **return stack**: 3840 cells (empty at `OP_R0` = `BBFC`) |
| `BC00 - BFFF` | 1 KB | free |
| `C000 - FFFF` | 16 KB | OPERATOR's **parameter stack**: 4096 cells (empty at `OP_S0` = `FFFC`) |

**The cache** (2026-12-15). The cache is 2-way, 8 KB (`../cache/cache.v`): addresses
equal mod 4 KB go into the same set of 2 lines. So what is used all the time sits in
sets of its own, and the other way of each set stays free for code:

| mod 4 KB | sets | what |
|---|---|---|
| `000 - 0FF` | 0 .. 15 | the globals around GP |
| `A00 - AFF` | 160 .. 175 | OPERATOR's user area around UP |
| `FFC` down | 255 down | OPERATOR's parameter stack |
| `BFC` down | 191 down | OPERATOR's return stack |
| `DFC` down | 223 down | the interrupts' parameter stack |
| `3FC` down | 63 down | the interrupts' return stack |

Until then OPERATOR's user area was at `1000` (in the same sets as the globals), and
OPERATOR's two stacks and the interrupts' parameter stack were empty at `xFFC`, all
in one set. The globals stay where they were (apps use their addresses).

### The globals (SYSTEM + `0000 - 03FF`, r30 = `$0077_0080`)

| SYSTEM + | GP + | name | what |
|---|---|---|---|
| `0000` | -128 | `IN-HEAD` | the input queue: where the handlers write |
| `0004` | -124 | `IN-TAIL` | where `KEY` reads |
| `0008` | -120 | `OUT-HEAD` | the output queue: where `EMIT` writes |
| `000C` | -116 | `OUT-TAIL` | where the handler reads |
| `0010` | -112 | `IN-WAIT` | the task asleep in `KEY`, woken by the input handlers |
| `0014` | -108 | `OUT-WAIT` | the task asleep in `EMIT` (queue full), woken by the TX handler |
| `0018` | -104 | `COL` | the cursor: column (0 .. 79) |
| `001C` | -100 | `ROW` | the cursor: row (0 .. 59) |
| `0020` | -96 | `COLOURS` | the text cell's upper bytes: font (bit 15 `$8000`: blinking), paper, ink |
| `0024` | -92 | `FRAMES`, `JIFFIES` | counted by the frame interrupt (vector 17), one a vertical sync |
| `0028` | -88 | `MILLIS` | the milliseconds since COLD, counted by timer 0 (vector 19) |
| `002C` | -84 | `FORTH-HEAP` | the FORTH heap's start, the dictionary's end (`DICT-LIMIT!`) |
| `0030` | -80 | `DICT-END` | the end of the dictionary |
| `0034` | -76 | `BOOTED` | where the image came from (1 flash, 2 card, 3 serial) |
| `0038` | -72 | `G_BRKT` | Ctrl-C: ms until the break (1: now), 0 none asked for |
| `003C` | -68 | `SCREEN` | facility: the task that owns it, 0 = free (`GET`, `RELEASE`) |
| `0040` | -64 | `SERIAL` | facility: the serial port's output |
| `0044` | -60 | `KEYS` | facility: the input |
| `0048` | -56 | `G_UART` | `$FFFF_0000`: the device addresses and constants, put here by COLD, so a handler gets one with one `LDR3` (it may not use T for a `LIT`) |
| `004C` | -52 | `G_IRQC` | `$FFFF_0400` |
| `0050` | -48 | `G_VIDEO` | `$FFFF_C000` |
| `0054` | -44 | `G_KBD` | `$FFFF_0600` |
| `0058` | -40 | `G_INQB` | the input queue's address |
| `005C` | -36 | `G_OUTQB` | the output queue's |
| `0060` | -32 | `G_QMASK` | 1023: a queue's index, round |
| `0064` | -28 | `G_DRV` | DRIVERS |
| `0068` | -24 | `G_LAST` | the compiler: the newest header's xt (`IMMEDIATE`, `RECURSE`, `;`) |
| `006C` | -20 | `G_LSP` | the LEAVE stack's pointer |
| `0070 - 0078` | -16 .. -8 | `G_CALLAT`, `G_CALLEND`, `G_CALLXT` | the last call compiled: where, HERE after it, what it calls (`;` makes it a jump) |
| `007C` | -4 | `G_LABEL` | the last place a branch goes to: no tail call there |
| `0080` | 0 | `G_CRLF` | `ACCEPT` ended at a CR: an LF right after it is not a line |
| `0084` | 4 | `G_CURSOR` | the cursor is shown (`KEY` waits) |
| `0088`, `008C` | 8, 12 | `G_ERRADDR`, `G_ERRLEN` | the word an error is about |
| `0090` | 16 | `G_ABORTMSG` | `ABORT"`: its message |
| `0094` | 20 | `G_EXCPC` | an exception: where it happened |
| `0098` | 24 | `G_BOARD` | `$FFFF_0200` (the board: BUTTONS, TICKS, CTRL) |
| `009C` | 28 | `G_KTAB` | the keyboard's table |
| `00A0` | 32 | `G_SD` | `$FFFF_0B00`: the SD card |
| `00A4` | 36 | `G_SDHC` | the card: -1 not started yet, 0 byte addresses (SDSC), 1 block addresses |
| `00A8` | 40 | `G_BNEXT` | the buffer taken next (in turn) |
| `00AC` | 44 | `G_BCUR` | the buffer of the last `BLOCK` / `BUFFER` (`UPDATE`) |
| `00B0` | 48 | `G_SCR` | `SCR` |
| `00B4` | 52 | `G_BLK` | `BLK`: the block `LOAD` interprets, 0 none |
| `00B8` | 56 | `G_SDBLKS` | the card's capacity in blocks of 512 bytes (from its CSD), 0 not known |
| `00BC` | 60 | `G_WTOP` | the text window's first row (`TEXT-WINDOW`) |
| `00C0` | 64 | `G_WROWS` | its rows |
| `00C4` | 68 | `G_WOFF` | how far it has scrolled: the video unit's SCROLL OFFSET |
| `00C8` | 72 | `G_KSPEC` | the keyboard's escape sequences (`kbd_special`) |
| `00CC` | 76 | `CLOCK-JIFFY` | the clock: the jiffies into this second (0 .. `VSYNC-RATE` - 1) |
| `00D0` | 80 | `CLOCK` | the time of day: the seconds since midnight (0 .. 86399) |
| `00D4` | 84 | `VSYNC-RATE` | the vertical sync rate: the jiffies a second (60, COLD) |
| `00D8` | 88 | `G_DAY` | 86400: the seconds of a day (for the frame handler) |
| `00DC` | 92 | `DAYS` | the date: the days since 2020-01-01, + 1 at midnight |
| `00E0` | 96 | `G_BRKTO` | the task the break goes to, 0 not decided yet |
| `00E4` | 100 | `G_PSTATE` | 0 no `PAUSE` since the Ctrl-C, 1 in `PAUSE`, 2 out of it |
| `00E8` | 104 | `BREAK-MS` | the ms a program has to read a Ctrl-C as a key (250; 0: no break key) |
| `00EC` | 108 | `G_TIMER` | `$FFFF_0700`: the timers (for timer 0's handler) |
| `00F0` | 112 | `G_T0ACK` | `$303`: T0CTRL with F, OVR cleared and EN, IE kept |
| `00F4` | 116 | `RECEIVED` | the length of the last `RECEIVE`'s payload (`RECEIVE-FILE`) |
| `00F8` | 120 | `CLOCK-RTC` | 0: the clock counts `VSYNC-RATE` jiffies a second; else `$FFFF_0900` (the real-time clock's I2C bus): a second at each fall of the DS3231's SQW |
| `00FC` | 124 | `G_I2C` | `$FFFF_0900`: the real-time clock's I2C bus (for its handler) |
| `0100` | | `GUI-CODE` | the GUI that runs now, by its code: 0 none, 1 LCARS (see below) |
| `0104` | | `GUI-XT` | the xt that starts the GUI loaded last, 0 none |
| `0108` | | `LISP-HEAP` | the Lisp heap's start, the FORTH heap's end (`LISP-LIMIT!`) |
| `010C` | | `SRC_LOG_P` | where `LOAD` writes which block is compiled where: `SRC-LOG` (`dictionary.md`), 0 nowhere |
| `0110 - 013F` | | `PEEP` | the compiler's peephole (`memmap.inc`: `P_LITAT` `P_LITEND` `P_LITVAL` `P_LITOP` `P_LITXT` the last literal or push, `P_CMPAT` `P_CMPEND` `P_CMPCC` `P_CMPN` `P_CMPV` the last comparison, `P_POPEND` `P_POPOP` the last pop of S; `dictionary.md`) |
| `0140` | | `INLINE-MAX` | `;` marks a colon word of at most so many bytes to be inlined (15 at COLD; `dictionary.md`) |
| `0144` `0148` | | `LERR_BLK` `LERR_IN` | `LOAD-ERROR`: the block the last LOAD ended in with an error, and `>IN` there |
| `014C` `0150` | | `UNCL_FWD` `UNCL_BACK` | `UNCLOSED`: the IF WHILE, and the BEGIN DO FOR, of the definition that are open |
| `0154` | | `LERR_EIN` | `>IN` in the text of the last `EVALUATE` that an error ended (`LOAD` takes it for `LERR_IN`) |
| `0158` | | `SBUF_AT` | where in `SBUF` the next string of `S"` goes |
| `0160 - 0177` | | `SD_RD` | the SD card's blocks being read or written, for another try: the command, the first block, where to or from, how many, the tries left; `0174` `SD-ERRORS` |
| `015C` `0178 - 017F` | | | free |
| `0180 - 01FF` | | `FORTH-WORDLIST` | the word list FORTH: 32 cells, the newest word of each thread (`dictionary.md`) |
| `0200 - 027F` | | `COMPUTER-WORDLIST` | the word list COMPUTER |
| `0280 - 02FF` | | `SYSTEM-WORDLIST` | the word list SYSTEM |
| `0300 - 037F` | | `ROOT-WORDLIST` | the word list ROOT (searched after every search order) |
| `0380 - 03FF` | | | free |

`GUI-CODE`, `GUI-XT`, `LISP-HEAP` and `PEEP` are beyond GP's reach (an `LDR3` reaches -128 ..
124): the kernel only clears them at COLD (`LISP-HEAP`: sets it), FORTH uses them by
their addresses. A GUI (LCARS,
`../gui/lcars`) sets `GUI-XT` to the word that starts it when it is loaded, and
`GUI-CODE` to its code while it runs (0 again when it ends). So

    GUI-CODE @                    // 0: no GUI runs; else which one (1 LCARS)
    GUI-XT @ ?DUP IF EXECUTE THEN // starts the GUI loaded last (0: none loaded)

A GUI does not start while `GUI-CODE` is not 0, and a program that takes the whole
screen (a game) refuses to start then: the screen is the GUI's. The codes: 1 LCARS;
a new GUI takes the next free one.

### The drivers' state (SYSTEM + `0C00`, `G_DRV`)

| + | what |
|---|---|
| `00` | the keyboard: the last report's key codes (8 bytes as KEYS0, KEYS1 give them) |
| `08` | Caps Lock: 0 or 1 |
| `10 - 2F` | free (the keyboard's handler keeps its registers on the interrupts' stack) |
| `30` | the report being looked at (8 bytes) |
| `38` | `D_S1`: `S1VARS`, the second serial port's state (for its handler) |
| `3C` | `D_BRKPOS`: the input queue's index after the last Ctrl-C |
| `40 - 4F` | `SD_CSD`: the card's CSD (`SD-CSD`) |
| `50 - 5F` | `SD_CID`: its CID (`SD-CID`) |
| `60 - 6B` | `D_CLICKS`: the presses of each mouse button |
| `6C` | `D_RKEY`: the key code held down and repeating (0 none) |
| `70` | `D_RMOD`: the modifiers of the last report |
| `74` | `D_RCNT`: ms until the next repeat |
| `78` | `D_RDELAY`: `KEY-DELAY`, ms before the first repeat (500; 0 no repeat) |
| `7C` | `D_RRATE`: `KEY-RATE`, ms between repeats (33) |

## A task area

Every task, OPERATOR too, has the same **user area** (512 bytes, UP = its start +
`$80`). A terminal task (one that runs the interpreter) has buffers as well; a
background task has the user area, a small HOLD and PAD (for number output) and its
stacks.

| part | OPERATOR | `TERMINAL` | `TASK` (background) |
|---|---|---|---|
| user area | +`1A00 - 1BFF` | 512 B | 512 B |
| TIB | +`1200 - 15FF` (1 KB) | 256 B | - |
| WORD's buffer | +`1600 - 16FF` | 256 B | - |
| HOLD (`HLD` grows down) | +`1700 - 17FF` | 256 B | 128 B |
| PAD | +`1800 - 19FF` | 256 B | 128 B |
| return stack | +`8000 - BBFF` (15 KB) | 1 KB (default) | 1 KB (default) |
| parameter stack | +`C000 - FFFF` (16 KB) | 1 KB | 1 KB |

(OPERATOR's addresses are SYSTEM + these: its UP is `$0077_1A80`; until 2026-12-15
its user area was at +`1000` and its return stack +`8000 - BFFF`.)

The words find the buffers through the user area (`'TIB`, `'WORD`, `'HOLD`, `'PAD`),
not through constants: the same `ACCEPT`, `WORD`, `<#` work in every terminal task.
`TASK` and `TERMINAL` take the area from the FORTH heap (`ALLOCATE`); `KILL` gives it
back.

### The user area (UP = the area + `$80`)

| offset | UP + | name | what |
|---|---|---|---|
| `00` | -128 | `STATUS` | 0 asleep, 1 awake |
| `04` | -124 | `LINK` | the next task's UP: the tasks are a ring |
| `08` | -120 | (PSP) | PSP while the task does not run |
| `0C` | -116 | (RSP) | RSP while it does not run |
| `10` | -112 | (FP) | FP |
| `14 - 20` | -108 .. -96 | (limits) | the task's PSPL, PSPH, RSPL, RSPH |
| `24` | -92 | `S0` | PSP when empty |
| `28` | -88 | `R0` | RSP when empty |
| `2C` | -84 | `BASE` | |
| `30` | -80 | `STATE` | 0 interpreting, -1 compiling |
| `34` | -76 | `H` | the dictionary pointer: `HERE` |
| `38` | -72 | `>IN` | |
| `3C` | -68 | `#TIB` | |
| `40` | -64 | `'TIB` | the task's TIB |
| `44` | -60 | `SOURCE-ID` | 0 the user, -1 a string (`EVALUATE`) |
| `48` | -56 | `'SOURCE` | the input's address |
| `4C` | -52 | `#SOURCE` | its length |
| `50` | -48 | `HLD` | |
| `54` | -44 | `'HOLD` | where `HLD` starts |
| `58` | -40 | `'WORD` | WORD's buffer |
| `5C` | -36 | `'PAD` | |
| `60` | -32 | `HANDLER` | `CATCH` / `THROW` |
| `64` | -28 | `CURRENT` | |
| `68` | -24 | `#ORDER` | |
| `6C - 88` | -20 .. 11 | `CONTEXT` | the search order, 8 cells |
| `8C` | 12 | `'KEY` | the task's `KEY` (vectored: other terminals later) |
| `90` | 16 | `'EMIT` | the task's `EMIT` |
| `94` | 20 | `NAME` | the task's name: the xt of `TASK name`, for `.TASKS` (0: OPERATOR) |
| `98` | 24 | `'LSP` | LSP, the Lisp stack's pointer, while the task does not run (PAUSE) |
| `9C - A0` | 28 .. 32 | (limits) | the task's LSPL, LSPH (PAUSE saves and loads them) |
| `A4` | 36 | `L0` | the end of the task's Lisp stack (0: none; Scheme's `L-STACK`, its GC) |
| `A8` | 40 | `'LSTACK` | the Lisp stack's memory when it came from the FORTH heap (Scheme's `LISP-STACK`), else 0: `KILL` and `BUILD` FREE it |
| `AC` | 44 | (MS) | the milliseconds the task still sleeps in `MS`, counted down by timer 0, which wakes it at 0 (0: no wait) |
| `B0` | 48 | (NOBRK) | `BREAK-OFF`: not 0, a Ctrl-C waits; `BREAK-ON` counts it down, `THROW` makes it 0 |
| `B4 - 1FF` | 52 .. | | `USER` variables (`USER` allots them; up to `FF` in reach of one `LDR3`) |

## The stacks

T and S (the top two of the parameter stack) and R (the top of the return stack)
are registers; only the rest of each stack is in memory. A stack grows down: a push
stores at the pointer, then takes 4 off; a pop adds 4, then loads.

**Empty** means the pointer is at the top of its stack (`S0`, `R0`), and T, S (or R)
hold nothing that counts. So `DEPTH = (S0 - PSP) / 4`, and the hardware does all the
checking (`../cpu/isa.md`, The stack limits). A stack from A up to B - 4 (B = A +
its size):

| register | value | exception | FORTH's `THROW` |
|---|---|---|---|
| `PSPH` | (B - 4) \| 1 | 9, a pop on the empty stack | -4 stack underflow |
| `PSPL` | (A - 4) \| 1 | 8, a push on the full stack | -3 stack overflow |
| `RSPH` | (B - 4) \| 1 | 11 | -6 return stack underflow |
| `RSPL` | (A + 256 - 4) \| 1 | 10 | -5 return stack overflow |

For OPERATOR: PSPH `$0077_FFFD`, PSPL `$0077_BFFD`, RSPH `$0077_BFFD`, RSPL `$0077_80FD`.

With T and S in registers this works out: on the empty stack a `DROP` pops the
memory (S moves to T, the memory to S), and the pointer is at PSPH: underflow,
exactly at depth 0 -> -1. A push from depth 0 stores the old S (nothing that counts):
from then on each cell in memory is one of depth.

The limits are the task's: PAUSE loads them with its pointers (`tasks.md`).

**Room for interrupts.** A device's interrupt runs on the interrupts' own stacks
(the processor's second bank, iPSP and iRSP: SYSTEM + 7000 .. 7FFF above, set by
COLD with their limits on), never on a task's. An exception (INTR / EXC, not
checked) still runs on the stacks of the task it comes in, so **every** task keeps 64
words below RSPL free (the 256 in RSPL above): its return stack is at least 1 KB. An
error in a handler (an exception there, an interrupt nobody expects) ends every
interrupt (EOI until none is in service), leaves the interrupt with RTI and THROWs on
the task's stacks (`throw_r0`).

The handlers of the exceptions 8 .. 11 put the task's stacks back and `THROW` the
codes above: in OPERATOR `?` with the message, then `ok` again; a background task
that does not catch it is stopped.

The Lisp stack (LSP, LSPL, LSPH: `../cpu/isa.md`, LISP) is not set up by the kernel:
a program that uses it (Scheme, `lisp.md`: `LISP-STACK`, from the FORTH heap) sets
the three registers, `L0` and `'LSTACK` in the user area. PAUSE saves and loads the three registers with the task's
other stacks (`U_LSP`, `U_LSPL`, `U_LSPH`), so each task can have its own. The
handlers of its exceptions 12 and 13 `THROW` -276 (Lisp stack overflow) and -277
(underflow).

Frames (`ENTER` / `LEAVE`, FP) are on the return stack, for locals later.

## The dictionary

One linked list per word list, newest first, in one region: the kernel's words come
with the image at `$400`.., the new ones follow at `HERE`, up to `DICT_END`
(`$200000`). Headers and code are together: each word's code right after its
header.

`H` is a user variable, as in polyFORTH: today only OPERATOR compiles; a second
terminal task would get its own part of the dictionary.

New code goes through the cache like data: a word compiled now can be run at once.
Only the 16-byte instruction buffer of fetch can hold old bytes, and a jump or a call
to the new word reloads it.

## The free memory (`0020_0000 - 0076_FFFF`): two heaps

The 5.4 MB above the dictionary are split in two:

| from | to | what |
|---|---|---|
| `FORTH-HEAP @` (`HEAP0` = `0020_0000` after COLD) | `LISP-HEAP @` | **the FORTH heap**: `ALLOCATE`, `FREE`, `RESIZE` (editor.fs), and the task areas |
| `LISP-HEAP @` (`LHEAP0` = `0057_0000` after COLD) | `HEAP_END` = `0077_0000` | **the Lisp heap**: the CONS heap of the LISP opcodes (L, HLIM); Scheme takes it in two halves, its two spaces (`lisp.md`) |

So COLD gives the FORTH heap 3.5 MB and the Lisp heap 2 MB (Scheme's two spaces of 1
MB, as before). Both boundaries can be moved, while nothing is in the heaps, so in the
**startup block** (`STARTUP`; COLD loads it before anything uses them):

| word (SYSTEM) | moves | needs |
|---|---|---|
| `a DICT-LIMIT!` | the dictionary's end, the FORTH heap's start (`FORTH-HEAP`, `DICT-END`: what `UNUSED` counts to) | `a` on a 16-byte line, `HERE` .. `LISP-HEAP @`, else THROW -24; the FORTH heap empty, else THROW -279 |
| `a LISP-LIMIT!` | the FORTH heap's end, the Lisp heap's start (`LISP-HEAP`; L = `a` + 1) | `a` on a 16-byte line, `FORTH-HEAP @` .. `HEAP_END`, else THROW -24; both heaps empty, else THROW -279, -274 |

    HEX 300000 DICT-LIMIT!  370000 LISP-LIMIT! DECIMAL
                            // 3 MB dictionary, 448 KB FORTH heap, 4 MB Lisp heap
                            // (Scheme: two spaces of 2 MB)

`NO-SCHEME` (FORTH, editor.fs) is `HEAP_END LISP-LIMIT!`: no Lisp heap at all, so the
FORTH heap gets everything from the dictionary's end to `HEAP_END` (5.4 MiB after COLD).
A CONS then traps at once (L > HLIM: THROW -257), and Scheme's LOAD refuses (`Scheme:
the Lisp heap is too small`). Like `LISP-LIMIT!`, it is for the startup block, before
anything is ALLOCATEd or CONSed:

    NO-SCHEME  .MEMORY      // the FORTH heap: 5.4 MiB, the Lisp heap: none
    .MEMORY                 // the dictionary, the heaps: what is used, what is free

COLD sets both back (`DICT_END` / `HEAP0`, `LHEAP0` in `memmap.inc`). `DICT-LIMIT!` does
not move the Lisp heap, `LISP-LIMIT!` not the dictionary: the order does not matter, as
long as each stays in its range.

**The FORTH heap** is a row of blocks, each on a 16-byte line: a header of 16 bytes,
then the data (what `ALLOCATE` gives: 16-aligned, not cleared).

| header | what |
|---|---|
| +0 | the block's size with the header, a multiple of 16; bit 0: in use |
| +4 | `HEAP_MAGIC` = `$A110CA7E` (`FREE`, `RESIZE` and `.MEMORY` check it) |
| +8, +12 | not used |

`ALLOCATE` takes the first free block that is large enough and splits off the rest;
`FREE` joins the block with its free neighbours, so two free blocks never touch and the
empty heap is always **one** free block over all of it: that is how the kernel knows it
is empty (COLD, `DICT-LIMIT!` and `LISP-LIMIT!` write that block, `heap_init`). `RESIZE`
grows a block in place into a free block after it, else moves it. The iors are the
standard's: -59 (`ALLOCATE`), -60 (`FREE`), -61 (`RESIZE`). None of them `PAUSE`s, so
the tasks need no lock.

**The Lisp heap** is used by `CONS` from L up to HLIM; COLD sets L = `LISP-HEAP` + 1,
HLIM = `HEAP_END` - 7. It counts as empty while L and HLIM are so: Scheme's `HEAP-INIT`
moves HLIM to the end of its first space, and from then on `LISP-LIMIT!` refuses.
L and HLIM are the same for all tasks; the tasks do not interrupt each other
(`tasks.md`), so a CONS is never cut in half by another task.

## The screen (`0078_0000 - 007F_FFFF`, write-through)

Writes go out 16 bytes at a time, only the bytes written: fastest in rising addresses,
a whole line of 16 bytes before the next. A read of another line than the last one read
goes to the SDRAM (`../cache/cache.v`).

The blitter (`../display/blitter.v`; `BFILL BLIT BLIT-KEY` in COMPUTER) works only here.

| address | what |
|---|---|
| `0078_0000 - 0078_4AFF` | the text: 60 rows of 80 cells (19,200 bytes) |
| `0078_4B00 - 0078_FFFF` | free (45 KB): e.g. a second text page (text_base is a register) |
| `0079_0000 - 007D_AFFF` | the pixels: 480 lines of 640 bytes |
| `007D_B000 - 007F_FBEF` | free (147 KB): `SPARE-RAM`, for tiles and pictures off the screen that the blitter copies onto it; Space Invaders keeps its images at the start (3,584 bytes), LCARS what a pop-up covers at the end (`UNDER`, `007E_D3F0`, 76,800 bytes) |
| `007F_FBF0 - 007F_FFFF` | `BLIT-ROW`: where `BLIT` puts a row that overlaps itself; before that, the boot loader's stacks are at `007F_FE00 - 007F_FFFF` until the kernel has set up its own |

## The SD card

FORTH's own: raw blocks of 512 bytes, its own files; a PC reads them with `flo32card`
(`../toolchain/README.md`), Windows itself does not know them. FORTH's blocks
are 4 KB (`BLK_SIZE`): block u is the card's sectors 8u .. 8u + 7 (`BLK_LBA` 0), up to
the card's capacity (its CSD: `BLOCKS`). FORTH puts everything on the card itself,
the boot image and the fonts too (over the serial port: `INSTALL`, `RECEIVE`).
`NEW-VOLUME` lays it out:

| FORTH's blocks | the range | what |
|---|---|---|
| 0 | | the **volume block** (`NEW-VOLUME`): `VOL_MAGIC` `$900DCA4D`, the card's name, the startup block, the ranges |
| 1 .. 255 | `BOOT` | the boot image (`INSTALL`): the loader boots it from card sector 8 (`SD_LBA`) |
| 256 .. 511 | `FONTS` | the fonts (`RECEIVE`): font n in card sectors 8 * 256 + 4n .. + 3, two to a block |
| 512 .. 1023 | `SYSTEM` | the system's source blocks: COLD loads the first (512) at every start, when it is a source block (S2 held: not); `source/file.fb`, the vocabulary FILE, is there (`make system`) |
| 1024 .. 1048575 | `SOURCE` | the user's source blocks: 1047552 blocks, 4 GB (a card below 8 GB: 1024 .. 65535) |
| 1048576 .. | `DIR` | the log of the files and directories (below; FILE, `source/file.fb`), from its second 4 MB on; the first 4 MB: directory blocks of the older kind: 1/16 (6.25 %) of the rest of the card, in whole 4 MB (1024 blocks); below 8 GB from 65536 |
| after `DIR` .. | `DATA` | the files' bytes: the rest of the card; 4 MB = 1024 blocks is the card's erase unit: a file of 4 MB or more begins at a whole one, smaller ones share one |

The **volume block** (block 0):

| bytes | what |
|---|---|
| 0 .. 3 | `VOL_MAGIC` = `$900DCA4D` |
| 4 .. 7 | the layout's version (2; 1: no `DIR`, no root) |
| 8 .. 11 | the startup block: `COLD` loads it (0: none; `STARTUP`) |
| 12 .. 15 | `VOL_ROOT`: the root directory's block, older kind (0: none): its entries are taken into the log when that is made |
| 16 .. 47 | the card's name (32 characters) |
| 48 .. 51 | the log's number (0: no log yet), written when the log's first checkpoint is complete |
| 64 .. | the ranges, 16 bytes each, up to the first that begins with 0: the name (8 capitals, spaces after), the first block, how many blocks |

`RANGE name` ( -- u n ) gives a range, `SET-RANGE` ( u n "name" -- ) changes one or
adds one; `FONT` takes its fonts from `FONTS` (`FONT_BLOCK`, 256, on a card without a
volume), `INSTALL` its image to `BOOT`.

**S2** held at reset: the loader passes over the flash and the card (the serial port
boots), and `COLD` does not load the startup block: a way out of a bad image or a
startup block that hangs.

The screen starts with font 0, Latin-1; font 1 is PETSCII, font 2 PETSCII's text set
(small letters), font 3 the book's font, font 4 LCARS (the GUI's: tall narrow
capitals; `../computer/README.md`, the fonts). Fonts 5 .. 7 are blank: not assigned,
free for programs (a game's own characters; the games use font 5). `FONT`
loads one from the card over any of the 8:

    FONT ( n f -- )      font n of the card into font f of the font RAM
                         (card sectors 8 * FONTS + 4n .. + 3 to FONT-ADDR f)
    FONT-ADDR ( f -- a ) where font f is: $FFFF_8000 + 2048 f (0 .. 7)

    1 1 FONT            // bold (the card's font 1) into font 1
    0 0 FONT            // the old normal font instead of Latin-1

The fonts go onto the card once: `256 RECEIVE` at the terminal, then the PC sends
`fonts.bin` (`make fonts PORT=COM4`, or `boot_serial.py --terminal-only --send
../computer/build/fonts.bin`).

A cell shows font f with f in its byte 1 (`COLOURS`, the globals). Bit 7 of byte 1
(`$8000` of the cell) makes it blink: the video unit's BLINK register (`$FFFFC03C`)
holds RATE, the frames it is shown and then hidden (30 after reset, once a second;
0: no blinking). With the bit in `COLOURS`, everything `EMIT` and `T!` write blinks.
Bit 6 of byte 1 (`$4000`), FLASH, swaps the cell's ink and paper while blinking
characters are shown, and not while they are hidden: the cursor is a FLASH cell
(with `0 BLINK-RATE!` it stays inverted).

    BLINK ." ALARM" -BLINK  // ALARM blinks, what follows does not
    15 BLINK-RATE!           // twice as fast

A **source block** (what `LOAD` and `LIST` take) is a header of 64 bytes, its first
word `SRC_MAGIC` = `$900DF00D`, then the text: 56 lines of 72 characters (`SRC_ROWS`,
`SRC_COLS`: 4,032 bytes), as many as fit the screen with a line number in front.
`NEW-SOURCE` makes one, `LINE` gives a line's address. The header:

| bytes | what |
|---|---|
| 0 .. 3 | `SRC_MAGIC` `$900DF00D` |
| 4 .. 35 | `SRC_TITLE`: the title, 32 characters (`TITLE`, `INDEX`) |
| 36 .. 39 | `SRC_NEXT`: `LOAD` goes on with this block (0: none; `CHAIN`) |
| 40 .. 43 | `SRC_SHADOW`: the block that documents this one (0: none; `SHADOW`, `DOC`) |
| 44 .. 47 | `SRC_VERSION`: + 1 every time the block is written |
| 48 .. 51 | `SRC_CRC`: the CRC-32 of the text (bytes 64 .. 4095), written with it |
| 52 .. 55 | `SRC_TIME`: last modified, the seconds since 2020-01-01 (written with it) |
| 56 | `SRC_KIND` (`SRC_TYPE`): 0 an ordinary block, 1 a part of a larger program, 2 an application, 3 a directory, 4 documentation; 16 .. the kinds of data files (below) |
| 57 | `SRC_FORMAT`: the format within the kind (source blocks: 0 FORTH, 1 Scheme) |
| 58 | `SRC_FLAGS`: bit 0 read-only, bit 1 hidden, bit 2 system (these three not used yet), bit 3 written by Scheme's `(save u)`, which may write over it (`lisp.md`) |
| 59 .. 63 | 0, not defined yet |

A source block read with a CRC that does not match (version not 0) is **damaged**:
`LIST` and `LOAD` refuse it (`source block damaged (its CRC)`, -261) until it is
read again (`EMPTY-BUFFERS`).

**The log** (the vocabulary FILE): `DIR` from its second 4 MB on, N blocks. Block number q
is at place q mod N; a round later q + N takes its place (the 4 MB ahead are erased
first). No block says where the log ends: the numbers go up from place 0 to the last one
written, which is found by halving. A block:

| bytes | what |
|---|---|
| 0 .. 3 | `$900D106B` |
| 4 .. 7 | the log's number, as in block 0: another's blocks do not count |
| 8 .. 11 | q, its own number |
| 12 .. 15 | 1 changes, 2 a part of a checkpoint, 3 its last block, 4 `CLEAN` was here |
| 16 .. 19 | the number of the last complete checkpoint's first block: reading begins there |
| 20 .. 23 | how many records |
| 24 .. 27 | when: the seconds since 2020-01-01 |
| 28 .. 31 | the CRC-32 of the 4,096 bytes with 0 here: a block half written does not count |
| 32 .. 35 | DATA is given out up to here |
| 36 .. 39 | `FS-LOST`: damaged blocks of the log that may have held changes (0: none; not 0: `CLEAN` refuses) |
| 64 .. | up to 31 records of 128 bytes |

A block that is damaged, or that the card cannot read in three tries, is left out. Is it in
the last checkpoint, the table is made from the checkpoint before it (the block in front of
a checkpoint has that one's number at +16) and all changes since. The next change then
writes a new checkpoint.

A record is a file, a directory or a further piece of a file; it is the same in the
table in memory (row 0 the root). The last one for a row counts:

| bytes | what |
|---|---|
| 0 .. 3 | a serial number, never used again |
| 4 .. 7 | the row of the directory it is in (a piece: of its file) |
| 8 .. 11 | the first block |
| 12 .. 15 | how many blocks, in a row |
| 16 .. 19 | the length in bytes |
| 20 .. 23 | when it was written |
| 24 | the kind: as `SRC_KIND`; 16 text, 17 image, 18 sound, 19 video, 20 font, 21 binary; 255 a piece |
| 25 | the format within the kind: 0 not known, 1 the flo32's own (PIX, PCM, VID, FNT, IMG), then the PC's (MP3, WAV, PNG, TXT, DOC, ...: `.FORMATS`) |
| 26 | 0 |
| 27 | 1 there, 0 deleted (in memory: free), 2 being written (in memory only) |
| 28 .. 35 | two cells for the kind: an image's width and height, a sound's samples a second and channels (`SET-SIZE`) |
| 36 .. 39 | a piece: the file's block it begins with |
| 40 .. 43 | how many further pieces the file has |
| 44 .. 47 | the row in the table |
| 64 .. 127 | the name: its length, then up to 63 characters |

A change is one block, so it is there or it is not; a file that takes another's place is
one block too (the new one and the old one deleted), and so is a file written on at its
end (the file, its last piece cut, the new pieces). The files' blocks hold only the
file's bytes (no header), so they stream straight to the hardware.

A **directory block** of the older kind (only read, once, when the log is made) has a source block's header with the
magic `DIR_MAGIC` = `$900DF11E`: 4 .. 35 the directory's name (the root: `/`), 36 .. 39
the directory's next block (more than 63 entries), 40 .. 43 the directory above (0: the
root), 44 .. 55 version, CRC and time as a source block's (the kernel writes and checks
them: `DAMAGED?`), 56 the kind 3. `LIST`, `LOAD` and `EDIT` refuse it. Then 63
entries of 64 bytes (`DIR_ENTRY`), a free one beginning with 0:

| bytes | what |
|---|---|
| 0 .. 31 | the name, 32 characters, spaces after (case-insensitive) |
| 32 .. 35 | the first block |
| 36 .. 39 | how many blocks (in a row) |
| 40 .. 43 | the length in bytes (a data file) |
| 44 .. 47 | when it was added: the seconds since 2020-01-01 |
| 48 | the kind: as `SRC_KIND`; 16 text, 17 image, 18 sound, 19 video, 20 font, 21 binary |
| 49 | the format within the kind: 0 not known, 1 the flo32's own (PIX, PCM, VID, FNT, IMG), then the PC's (MP3, WAV, PNG, TXT, DOC, ...: `.FORMATS`) |
| 50 | the flags (as `SRC_FLAGS`) |
| 51 | 0 |
| 52 .. 59 | two cells for the kind |
| 60 .. 63 | 0 |

A directory's entry (kind 3) has the directory's block as its first block.

`SD-READ` / `SD-WRITE` ( addr lba -- ior ) are the card's blocks themselves, `SD-READS` /
`SD-WRITES` ( addr lba n -- ior ) n of them in one command (CMD18 and CMD12; ACMD23,
CMD25 and CMD13), `SD-ERASE` ( lba n -- ior ) erases (CMD32, CMD33, CMD38); `BLOCK`,
`BUFFER`, `UPDATE`, `SAVE-BUFFERS`, `EMPTY-BUFFERS`, `FLUSH`, `LOAD`, `THRU`, `LIST`
the standard words on FORTH's blocks, with the four buffers (`BUFS`, `BTAB`): a buffer
that is needed for another block is written back first if it was changed. `LOAD` pins
its block's buffer while it interprets the text (`PINS`): another block never takes
it, so a `LOAD` in a `LOAD` (an app's block loading its other blocks), or a program
that reads blocks while it runs from a `LOAD` (LCARS's directories), leaves the text
in place. Three `LOAD`s can nest (the fourth buffer stays for `BLOCK`); one more:
THROW -275. QUIT clears the pins before each line (an error may have left one). The card
is started when it is first used, as the loader starts it (CMD0, CMD8, ACMD41,
CMD58 or CMD16), then its CSD (CMD9: the capacity) and its CID (CMD10: maker,
product, serial) are read, and it runs at 21 MHz; after an error it is started
again the next time. `SD-INFO` shows what the CSD and the CID say.

## Changes to what is there

- the image stays at 0: `forth.cfg` links it there, `flo32img` without
  `--load`.
- r30 and r31 are reserved (GP, UP): no handler and no code word may use them for
  anything else.
- the LISP heap of the old demo OS (1 MB .. 7.5 MB) moves to the free memory above the
  dictionary: the Lisp heap, after the FORTH heap.
