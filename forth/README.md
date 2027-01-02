# FORTH on the flo32

After the boot loader (`../computer/boot.s`) the flo32 is a FORTH machine: `forth.s` is
the kernel, loaded into the SDRAM at 0 like any image the loader loads. It takes
words from the serial port and the keyboard alike, and answers on the screen and the
serial port.

```
make            build/forth.img (rename Makefile.txt to Makefile first)
make test       boot it on the whole computer in simulation and talk to it (forth_tb.v)
make boot-serial PORT=COM4
                load the bitstream (../computer/build/top.fs), boot build/forth.img
                over the serial port, then a terminal: type to FORTH (Ctrl-] stops)
make term PORT=COM4
                only the terminal (FORTH already runs)
make burn       build/forth.img into the flash at $400000: the loader boots it by
                itself from then on (and make term to talk to it)
```

For `boot-serial` the flash must hold no image at `$400000` and the card slot be empty,
so the loader gets to the serial port (as `../computer`'s `make boot-serial`). The
terminal sends each key as you press it in cmd, PowerShell, Windows Terminal, or the
MinGW shell through winpty: `make boot-serial PORT=COM4 PYTHON="winpty python"`.
Without winpty (plain mintty) it sends a line at a time. Any terminal program at
115,200 baud 8N1 works as well (PuTTY, Tera Term), once the image is in.

On the board:

```
flo32 boot
flash: no image
sd card: no card
serial port: send the image
loading 000034CC bytes to 00000000 ok, start at 00000000
flo32 FORTH, 2080656 bytes free
> : SQ DUP * ;
 ok
> 7 SQ .
49  ok
> 
```

The loader's phases show on the screen and by beeps (the board's LEDs are gone: their
pins are the interrupt inputs).

## What is where

| file | what |
|---|---|
| `forth.s` | the kernel: the vector table, the interrupt handlers, COLD, the words |
| `wordlists.fs` | the word lists and the search order, written in FORTH, part of the kernel (`.incbin`, first): `VOCABULARY ALSO ONLY ORDER ...` |
| `asm.fs` | the assembler, the vocabulary ASSEMBLER, part of the kernel (`.incbin`, second): `CODE ... END-CODE`, `[ASM ... ASM]` |
| `editor.fs` | words written in FORTH, part of the kernel (`.incbin`, last; it may use `CODE`): COLD compiles them; `EKEY`, the block editor `EDIT` |
| `assembler.md` | the assembler: its syntax, the code words, examples |
| `memmap.inc` | the memory's numbers, the globals' and the user area's offsets (the kernel includes it) |
| `forth.cfg` | the linker's configuration: the image at 0 |
| `memory.md` | the memory: the system area, the globals, a task's area, the stacks |
| `dictionary.md` | the headers, compiling, inlining, the line rule, the control structures |
| `tasks.md` | the tasks and PAUSE |
| `lisp.md` | LISP: the CPU's support, the Scheme (`source/scheme.fb`), its heap, GC and Lisp stack, its compiler to flo32 code, integers of any size and decimal numbers, hash tables, string ports, `call/cc`, saving definitions to the card and changing them in the block editor, Scheme in several tasks |
| `forth_tb.v` | the test bench: the whole computer boots the kernel from the flash's model |
| `reference.md` | every word, alphabetically: its stack effect and what it does |
| `tools/reference.py` | makes `reference.md` from `forth.s`, `wordlists.fs`, `asm.fs`, `editor.fs` and `source/file.fb`, and `source/words.fb` from the same and the tables of `lisp.md` (`make reference`) |
| `tools/card.py` | a new board and a new card in one go: the bitstream into the flash, then over the serial port the kernel, NEW-VOLUME, INSTALL, every app and the LCARS GUI (`make card PORT=COM4`; `../docs/boot-images.md`) |
| `tools/mp3gen.py` | makes and checks the transforms (DCT, IMDCT) of `source/mp3.fb` in assembler (`make mp3gen`) |
| `tools/put.py` | files and directories from the PC onto the card, fast (`make put`) |
| `tools/get.py` | the other way: files and directories from the card onto the PC (`make get`) |
| `tools/blocks.py` | makes source blocks of a text file (`.fb`) for `RECEIVE` (`make blocks`) |
| `tools/fetch.py` | the other way: blocks edited on the board back into their `.fb` and `.scm` files (`make fetch`) |
| `tools/update.py` | the changed blocks of the `.fb` and `.scm` files onto the card, nothing to type (`make update`) |
| `source/` | FORTH source for the card, as `.fb` files: `file.fb`, the vocabulary FILE, the files and directories (blocks 512 .., the range SYSTEM: COLD loads it; `make system`); `demo.fb`, the flo32 demo (blocks 1024 .., `1024 LOAD` runs it); `mp3.fb`, the MP3 decoder (blocks 5200 .. 5261; `PLAY` and LCARS's player load it; `make mp3`); `fft.fb`, the FFT (blocks 5300 .. 5305; LCARS's player loads it; `make fft`); `fixed.fb`, 64-bit fixed-point numbers (blocks 4900 .. 4903; `4900 LOAD` loads it; `make fixed`); `astro.fb`, calendar and time for astronomy (blocks 4950 .. 4969; `4950 LOAD` loads it; `make astro`); `inflate.fb`, the unpacker for PNG and ZIP (blocks 5310 .. 5323); `zip.fb`, ZIP archives (blocks 5330 .. 5339; `UNZIP` and `ZIP-LS` load it); `png.fb`, the PNG decoder (blocks 5350 .. 5365; `SHOW` loads it; `make png`); `jpeg.fb`, the JPEG decoder (blocks 5370 .. 5399, its part for progressive ones, `jpegp.fb`, 5600 .. 5617; `SHOW` loads it; `make jpeg`); `words.fb`, what every word and every Scheme name does, made by `make reference`, for LEDIT's Ctrl-W (blocks 5400 .. 5567; `make words`); `scheme.fb`, the Scheme (blocks 5000 .., `5000 LOAD` starts it: `lisp.md`); `firefly.fb`, Firefly, a maze chase whose maze mixes text and graphics block by block (blocks 1400 .., `1400 LOAD` starts it; `preview-firefly.png`); `lander.fb`, Lunar Lander: the instruments, the pads' numbers and the messages are text cells over the graphics moonscape, the lander and its flame turned sprites (blocks 1500 .., `1500 LOAD` starts it; `preview-lander.png`); `brickfall.fb`, Brickfall, falling bricks: the well is text cells (a square is 2 x 2 cells of font 5), over a graphics background, with the tune Korobeiniki (blocks 1600 .., `1600 LOAD` starts it); `defense.fb`, City Defense, missiles over six cities: aimed with the mouse (its pointer a cross hair), the trails drawn in pixels, each ball of fire 4 sprites of a quarter disc flipped, its colour a flashing palette entry (blocks 1700 .., `1700 LOAD` starts it); `swarm.fb`, Star Swarm, an insect swarm that flies in, sways and dives: 20 sprites steered along loops by a sine table, falling stars in pixels, the panel text; the ship follows the keys or the mouse, Space or the left button fire (blocks 1800 .., `1800 LOAD` starts it); `pwm.fb`, the PCA9685 module's 16 PWM outputs on the I2C bus, servos and LEDs: `PCA-INIT PCA-HZ PWM! DUTY! SERVO SERVO-US SWEEP .PCA PCA-OFF`, the helpers in the vocabulary PCA (blocks 1900 .., `1900 LOAD` loads it and starts the module at 50 Hz; `../computer/README.md`, the PWM module); `patrol.fb`, Rim Patrol, a shooter over a blue planet: eight kinds of enemies, asteroids and a dreadnought of 6 sprites whose reactor must be open to be hit, fuel from supply beams, a gun that overheats, a drag field that slows the enemies; near stars that pass over the moons (each keeps the pixel under it), the messages in LAYER 3 cells; started from LCARS (BROWSE) it goes back there after ESC (blocks 2000 .., `2000 LOAD` starts it; `preview-patrol.png`) |
| `tools/skytest.py` | tests what LCARS's astronomy viewer (`../gui/lcars/skyview.fb`) reckons, on the PC, against JPL's positions (`make test-sky`) |
| `tools/skydata.py` | makes that viewer's blocks of stars and constellations from the data of d3-celestial; only needed to change them |
| `tools/moondata.py` | makes that viewer's blocks of the orbits of the planets' moons, fitted to JPL's positions (it fetches them); only needed to change them |
| `tools/deepdata.py` | makes that viewer's block of Messier's 110 objects from d3-celestial's `messier.json`; only needed to change it |
| `tools/issdata.py` | fetches the orbits of the ISS and Tiangong for that viewer (CelesTrak) and makes its block of them, 19190; `make iss PORT=COM4` sends it, too |
| `tools/timetest.py` | tests `source/fixed.fb` and `source/astro.fb`, the fixed-point numbers and the time for astronomy, on the PC (`make test-time`) |
| `tools/heads.py` | fills in and checks the headers' links and lengths in `forth.s` |

## The kernel

- **Subroutine threaded, with inlining.** A colon definition is flo32 code: calls
  (`JSRS`, `JSR`, `JSRL`, the shortest that reaches) of the words it uses, the
  primitives copied in (`DUP`, `+`, `@`, `>R`, `I`, a `VARIABLE`, a `CONSTANT`, ...),
  literals as `DUP LIT8 / LIT16 / LIT24 (+ LITH)`. `;` and `EXIT` make a last call a
  jump (`JSRx` -> `JMPx`: bit 0 of the opcode). A peephole fuses a literal with the
  operation after it (`1 +` is `INC`, `8 LSHIFT` is `LSLI 8`, `5 =` is `CMPI2 T, 5`
  `SET EQ`, ...) and a comparison with the `IF` / `WHILE` / `UNTIL` after it (a branch
  on its flags, no flag made). A pop right before a push cancels with it (`+ 5`, `! R@`,
  `+ DUP`: no memory access), and `OVER +`, `DUP >R`, `R> DROP` are one instruction:
  `dictionary.md`. Colon words of up to 15 bytes with no call, no jump and nothing on the
  return stack are copied in too (`INLINE-MAX`).
- **Words written in FORTH**: `wordlists.fs`, `asm.fs` (the assembler) and `editor.fs`
  are in the kernel's image as text, in that order, and COLD compiles them (`EVALUATE`)
  before the banner, in about 0.3 s (most of it `(FIND)` going through the word
  list). An error in them is shown, and FORTH starts all the same.
- **The assembler**: the vocabulary ASSEMBLER (`asm.fs`, `assembler.md`): words in
  flo32 code, `CODE name ... RET, END-CODE`, inlined ones with `END-INLINE`, and code
  in a colon definition between `[ASM` and `ASM]`.
- **Every word's code starts at a 16-byte line**, the header right in front of it
  (`dictionary.md`); the compiler keeps the line rule.
- **The stacks**: T, S and R are registers; the hardware checks both stacks against
  their limits, so an underflow or overflow is an ordinary `THROW` (-4, -3, -6, -5),
  even in the middle of a word. OPERATOR has 4096 cells of parameter stack and 3840
  of return stack.
- **Input**: one queue of 1 KB that the serial port's interrupt (vector 22) and the
  keyboard's (vector 26: USB key codes to characters, the **US layout**, Shift, Caps
  Lock, Ctrl; Num Lock, Caps Lock and Scroll Lock light their LEDs, Num Lock on after
  COLD; the numeric keypad gives its digits with Num Lock on, else, or with Shift, the
  keys of the middle block: Insert, End, the arrows, ...; the ISO key left of Z gives
  `\` and `|`) fill. A key held down repeats (timer 0: after `KEY-DELAY` ms, 500,
  then every `KEY-RATE` ms, 33; only while the queue is empty, so nothing piles up
  behind a slow program). The keys without a character (F1 .. F12, the arrows, Insert,
  Delete, Home, End, Page Up, Page Down) go in as the escape sequences an xterm sends
  (`ESC [ A`, `ESC O P`, `ESC [ 15 ~`, ...), so the keyboard and a terminal on the
  serial port give the same bytes: `EKEY` makes one key of them, `ACCEPT` leaves them
  out (`boot_serial.py` sends them from a Windows console too). `KEY` takes from it; with nothing there the task sleeps in
  `PAUSE`, and with no task awake the processor `WAIT`s for an interrupt.
- **Interrupts** run on their own stacks: the processor's second bank of PSP and RSP
  (iPSP, iRSP: 2 KB each at the top of the system area, set by COLD with their
  limits), so a task's stacks need no room for them and are never touched. No
  register is kept for the handlers: each saves what it uses on its own stack
  (`ISAVE` / `IREST` in `forth.s`). An error in a handler ends the interrupts and
  `THROW`s on the task's stacks.
- **Output**: `EMIT` writes to the screen and into a 1 KB queue that the serial port's
  TX interrupt empties. After a hardware reset the screen goes on below the
  loader's lines; `COLD` typed (or in a program) clears it (`CLS`) before it prints
  anything. The screen scrolls at the bottom of the text window; green on
  black, font 0 Latin-1
  (the byte as it is). The cursor (the cell's ink and paper swapped) shows while
  `KEY` waits. Fonts 1 and 2 are PETSCII (capitals and graphics, small letters), font
  3 the book's font, font 4 LCARS (the GUI's), fonts 5 .. 7 blank and free for
  programs (`../computer/README.md`, the fonts).
- **The text window**: `top rows TEXT-WINDOW` makes rows top .. top + rows - 1 the
  rows that scroll (then `PAGE`: the window blank, the cursor at its top);
  `TEXT-WINDOW@ ( -- top rows )`. After a boot it is the whole screen (0 60); COLD keeps
  the window the video unit has (the loader sets none: after a reset). Scrolling
  is done by the video unit: its SCROLL register makes the window's rows go round by
  an offset, so a scroll writes the register and blanks one row (80 words) instead of
  copying the screen (19,200 bytes). The rows outside the window keep their text and
  do not scroll (`AT-XY` reaches them): graphics rows, a status line.
  `PAGE` clears only the window.
- **Errors**: `QUIT` runs each line under `CATCH`; an error says what it was (`FOO ?`,
  `stack underflow`, `division by zero`, `I compile only`, an `ABORT"` message),
  empties the stack, and FORTH goes on. An undefined opcode, a full CONS heap or an
  unexpected interrupt is a `THROW` too, with the address where it happened.
  `EVALUATE` (so `LOAD` and `INCLUDED` too) puts the input back before it passes an error
  on: after a `CATCH` the rest of the line or block goes on. `CATCH` itself leaves `>IN`,
  so a name that the word had read is not read again.
- **The SD card** is FORTH's own, and never goes into a PC: the card's 512-byte
  blocks with `SD-READ` / `SD-WRITE` (many in one go: `SD-READS`, `SD-WRITES`), and FORTH's blocks on it, of **4 KB** each (not
  the traditional 1 KB): block u is the card's blocks 8u .. 8u + 7, as many as the
  card holds (`BLOCKS`). Four buffers. Block 0 is the **volume block**, with the
  ranges (below): the boot image, the fonts, the source blocks, data. The card is
  started when it is first used (SDHC, SDXC or SDSC, as the loader does; it reads
  its CSD and CID then) and again after an error. A card that the boot loader left in
  the middle of a block (loaders before this one read only block 0's header) still
  sends the rest of it: FORTH repeats CMD0 until the card answers.
- **The prompt**: `> ` in front of every line; Enter starts a new line, so what the
  line prints begins below it, then ` ok`.
- **Comments**: `( ... )` (FORTH's own, within a line), `// ...` to the end of the
  line (as in C++; in a block: to the end of its 72-character line) and `/* ... */`
  (as in C), which may go over lines: in a block over its lines, at the terminal
  FORTH reads more lines until the `*/` comes. (`\` is `//` here.)
- **Numbers**: in `BASE`, with `$` (hex), `#` (decimal), `%` (binary) in front, `-`,
  or `'c'` for a character. Division is symmetric (`/MOD`, `SM/REM`); `FM/MOD` floors.
  `/`, `MOD` and `/MOD` divide directly, 33 `DIVS` in a row; the words on doubles go
  through `udiv`, so use the single ones where the number fits a cell.

## The break key

**Ctrl-C stops a program that does not come back**, on the keyboard and in the terminal:

    > : HANG BEGIN AGAIN ;  HANG
    interrupted
    >

It is a `THROW -28` in the middle of the program: the prompt is back, every definition
and variable is still there. `CATCH` catches it like any other THROW.

- **A program that reads its keys decides itself.** Ctrl-C goes into the input queue as
  character 3. A `KEY` that takes it within `BREAK-MS` (250 ms) just gets a 3: the editors
  and the games are not stopped in the middle, they ignore it and have their own key to
  leave (ESC, in `EDIT` F12). So `BEGIN KEY DROP AGAIN` cannot be stopped. `ACCEPT` ends with -28: at the
  prompt Ctrl-C drops the line.
- **Which task.** The one that has not come to `PAUSE` since the Ctrl-C, whichever it is:
  it holds up all the others. When the tasks take their turns, OPERATOR, also when it
  sleeps in `MS` or `STOP`; a well-behaved background task goes on (`HALT`, `KILL`). A
  background task without a `CATCH` stops for good, as after any error.
- **What was typed** before the Ctrl-C is dropped, what comes after it stays.
- **What must not be cut in half**: `BREAK-OFF ... BREAK-ON`, nested if need be. A Ctrl-C
  in between happens at the last `BREAK-ON`; a `THROW` ends every `BREAK-OFF` of the task.
  The kernel does it for the card and the block buffers, `ALLOCATE FREE RESIZE` for the
  FORTH heap, Scheme for its GC and its compiler.
- `0 BREAK-MS !` turns it off. The screen's mode, sprites and sounds stay as the program
  left them, as after any error: `WARM` puts them back.

The input handlers start the count (`inq_put` in `forth.s`), timer 0's handler does the
rest (`@brk` in `irq_timer0`), `PAUSE` when the task is not running just then.

**`WARM`** puts everything back in order as `COLD` does, but keeps what was defined: the
words, the variables, the FORTH heap, a loaded Scheme, the changed blocks in their
buffers (neither written nor dropped).

| | after Ctrl-C or an error | `WARM` | `COLD` |
|---|---|---|---|
| the stacks empty, the prompt | yes | yes | yes |
| text on the whole screen, green on black, cleared | no | yes | cleared; the text window stays |
| sound, sprites, mouse pointer, timer 1 off | no | yes | sprites and mouse |
| `DECIMAL`, `ONLY FORTH DEFINITIONS`, `KEY`, `EMIT`, the keys' repeat, the break key | no | yes | yes |
| the other tasks | go on | `HALT`ed: `ACTIVATE` starts them again | gone |
| the definitions, the heaps | kept | kept | gone |

The palette, the fonts and the pixels stay as they are. In Scheme, `(forth "WARM")` leads
to FORTH's prompt; `SCHEME` goes back, with all its definitions; its tasks have ended as if
killed. A hardware reset always starts from scratch: the loader reads the kernel again.

## The words

| | |
|---|---|
| stacks | `DUP DROP SWAP OVER NIP TUCK ROT -ROT 2DUP 2DROP 2SWAP 2OVER ?DUP PICK DEPTH >R R> R@ 2>R 2R> RDUP RDROP` |
| arithmetic | `+ - AND OR XOR INVERT NEGATE 1+ 1- 2* 2/ CELL+ CELLS CHAR+ CHARS ABS MIN MAX UMIN UMAX LSHIFT RSHIFT ARSHIFT LROTATE RROTATE * UM* M* S>D UM/MOD SM/REM FM/MOD /MOD / MOD */MOD */` |
| bits | `PCNT` (the 1 bits), `CLZ` (the leading 0 bits), `RBIT` (the bits reversed), `LOG2` (the highest 1 bit, -1 for 0): one opcode each (`../cpu/isa.md`, 0x89) |
| doubles | `UM+ D+ D- M+ DNEGATE DABS D2* D2/ D0= D= D< DU<` (kernel: ADC / SBC, ROLC / RORC), `D. D.R D>S DMAX DMIN 2CONSTANT 2VARIABLE` (a double is lo hi, hi on top) |
| comparisons | `= <> < > <= >= U< U> U<= U>= 0= 0<> 0< 0> 0<= 0>= WITHIN TRUE FALSE BL` |
| memory | `@ ! C@ C! +! 2@ 2! COUNT /STRING CMOVE CMOVE> MOVE FILL` |
| variables | `BASE STATE >IN HEX DECIMAL PAD SOURCE` |
| the system's variables (vocabulary SYSTEM) | `CONTEXT #ORDER CURRENT INLINE-MAX UNCLOSED VOC-LINK DICT-LIMIT! LISP-LIMIT! FORTH-HEAP LISP-HEAP` |
| the frames, the clock (COMPUTER) | `FRAMES JIFFIES CLOCK CLOCK-JIFFY VSYNC-RATE DAYS TIME@ TIME! .TIME DATE@ DATE! .DATE TIME&DATE DAYS>DATE DATE>DAYS NOW .STAMP` |
| the break key | `BREAK-OFF BREAK-ON`; `BREAK-MS` (COMPUTER) |
| the timers (COMPUTER) | `MILLIS MS CPU-HZ CYCLES T1-START T1-STOP T1? T1-WAIT` |
| the performance counters (COMPUTER) | `PERF PERF-START PERF-STOP PERF@ .PERF PERF-IO` |
| the second serial port (COMPUTER) | `UART1-OPEN UART1-CLOSE UART1-BAUD UART1-KEY? UART1-KEY UART1-EMIT UART1-TYPE UART1-CR UART1-FLUSH UART1-STATUS UART1-LOST UART1-TERM` (RX pin 20, TX pin 26; received on interrupt line 8, vector 24, into a 1 KB queue) |
| buttons and interrupt inputs (COMPUTER) | `BUTTONS@ BUTTON? S1-BUTTON S1-RESET EXT@ EXT? EXT-MODE EXT-IRQ EXT-FILTER EXT-CTRL!` |
| the sound (COMPUTER) | `SOUND-ON SOUND-OFF SOUND-TO SOUND-OUT SPEAKER HDMI STEREO MONO STEREO? LOUDNESS SAMPLE-RATE TONE TONE? NOTE BEEP SAMPLE SAMPLE2`; the banks: `SND-START SND-STOP SND-PUT SND-PUT2 SND-WAIT SND-ROOM SND-EMPTY? SND-UNDER SND-VARS` |
| the GUI (COMPUTER) | `GUI-CODE GUI-XT` (the GUI running now, 0 none; the xt that starts the GUI loaded last: `memory.md`, the globals) |
| the device addresses (COMPUTER) | `TEXT-RAM PIXEL-RAM UART-IO UART1-IO SD-IO BOARD-IO SOUND-IO IRQC-IO FLASH-IO KBD-IO TIMER-IO FONT-RAM VIDEO-IO PALETTE SAMPLE-RAM` |
| dictionary | `HERE ALLOT ALIGN ALIGNED , C, UNUSED >BODY EXECUTE` |
| the FORTH heap | `ALLOCATE FREE RESIZE .MEMORY HEAP-STATS HEAP-CHECK LISP-USED NO-SCHEME` (`memory.md`, the free memory) |
| tasks | `PAUSE STOP WAKE SLEEP UP@` (kernel); `TASK TERMINAL BUILD ACTIVATE HALT KILL TASK-NAME GET RELEASE HIS USER .TASKS .NAME OPERATOR STATUS LINK S0 R0 'LSP L0 'LSTACK` and the facilities `SCREEN SERIAL KEYS` (`tasks.md`) |
| terminal | `EMIT KEY KEY? EKEY TYPE CR SPACE SPACES PAGE AT-XY ACCEPT` (and `(EMIT) (KEY)`, the vectors' defaults) |
| keys (`EKEY`) | `K-UP K-DOWN K-RIGHT K-LEFT K-HOME K-END K-INSERT K-DELETE K-PRIOR K-NEXT K-F1` (Fn is `K-F1 n + 1-`) |
| text and graphics (COMPUTER) | `TEXT-WINDOW TEXT-WINDOW@ CLS CLG T-ROW G-ROW T-COL G-COL T-XY G-XY TEXT GRAPHIC T-WINDOW T! COLOURS LAYER! LAYER@ LAYER-XY! LAYER-XY@ LAYER-ALL BLINK -BLINK BLINK-RATE! BLINK-RATE@ PAL! ALPHA! PAL-START START-COLOUR P! P@ P-HLINE P-VLINE P-LINE P-RECT G-RECT SCREEN-SAVE SCREEN-RESTORE` |
| the blitter (COMPUTER) | `BLIT? BLIT-WAIT BFILL BLIT BLIT-KEY SPARE-RAM BLIT-ROW BLIT-IO` (and `(BLIT) (BLIT-ROW) (BLIT-UP)`) |
| sprites (COMPUTER) | `SPRITE SPRITE-XY! SPRITE-XY@ SPRITE-PATTERN SPRITE-ON SPRITE-OFF SPRITE-SET SPRITE-CLEAR SPRITE-LOOK! SPRITE-LOOK@ SPRITES-OFF SPRITES-HOLD SPRITES-SHOW S-ON S-HFLIP S-VFLIP S-X2 S-Y2 PATTERN PATTERN! PATTERN-FILL PATTERN-PIXEL! GRAB COLLISIONS SPRITES-OVER? FRAME-WAIT SPRITE-RAM SPRITE-IO PATTERN-RAM` |
| the mouse (COMPUTER) | `MOUSE-ON MOUSE-OFF MOUSE-SHOW MOUSE-HIDE MOUSE@ MOUSE-X MOUSE-Y MOUSE-XY! MOUSE-CELL MOUSE-BUTTONS MOUSE-BUTTON? MOUSE-CLICK? MOUSE-WHEEL MOUSE-WHEEL? WHEEL-KEY WHEEL-SKIP WHEEL-DIV WHEEL-REST K-WHEEL-UP K-WHEEL-DOWN MOUSE-POINTER MOUSE-ARROW MOUSE-HOT` |
| numbers out | `HOLD <# # #S #> SIGN . U. .R U.R ? .S DUMP` |
| numbers in, parsing | `NUMBER? PARSE-NAME PARSE WORD CHAR ( // /* .(` |
| finding | `(FIND) FIND ' WORDS` |
| word lists | `FORTH-WORDLIST SYSTEM-WORDLIST COMPUTER-WORDLIST ROOT-WORDLIST WORDLIST SEARCH-WORDLIST (SEARCH) GET-ORDER SET-ORDER GET-CURRENT SET-CURRENT ONLY ALSO PREVIOUS FORTH SYSTEM COMPUTER DEFINITIONS ORDER VOCABULARY` |
| interpreter | `INTERPRET EVALUATE CATCH THROW ABORT QUIT WARM COLD` |
| defining | `HEADER : :NONAME ; IMMEDIATE CREATE VARIABLE CONSTANT DOES> VALUE TO 2CONSTANT 2VARIABLE` |
| the assembler (ASSEMBLER) | `CODE END-CODE END-INLINE [ASM ASM]`; the registers `R0 .. R31 T S R L PC PSP RSP FP ...`, the conditions `EQ NE CS HS CC LO MI PL VS VC HI LS GE LT GT LE A TZ`, every instruction of `../cpu/isa.md` as its mnemonic with a comma (`DUP, MOVR, LDR3, CBR, ...`), `IF, ELSE, THEN, BEGIN, UNTIL, AGAIN, WHILE, REPEAT,`, `CALL, GOTO, BR, NEXT, LIT, LDA,` (`assembler.md`) |
| compiling | `[ ] COMPILE, LITERAL RECURSE ['] [CHAR] POSTPONE EXIT` |
| control | `IF ELSE THEN BEGIN UNTIL AGAIN WHILE REPEAT DO ?DO LEAVE LOOP +LOOP UNLOOP I J FOR NEXT CASE OF ENDOF ENDCASE` |
| strings | `S" ." ABORT"` |
| the SD card (COMPUTER) | `SD-INIT SD-INFO SD-BLOCKS SD-CSD SD-CID SD-READ SD-WRITE SD-READS SD-WRITES SD-ERASE SD-ERRORS CRC32 CRC32+ FONT` |
| the fast transfer | `SERIAL-GET`; `UART-READ SERIAL-FAST` (COMPUTER) |
| blocks | `BLOCKS BLOCK BUFFER UPDATE SAVE-BUFFERS EMPTY-BUFFERS FLUSH BLK SCR NEW-SOURCE LINE LOAD THRU \S ?\S \\S ?\\S LIST` |
| conditional text | `[IF] [ELSE] [THEN] [DEFINED] [UNDEFINED]` (and their helpers `(SKIP) SAME-NAME? C-UPPER`) |
| source blocks | `TITLE CHAIN SHADOW DOC INDEX EDIT BLOCK-TYPE! BLOCK-TYPE@ BLOCK-FORMAT! BLOCK-FORMAT@ MODIFIED@ TYPE-INDEX APPS SOURCE-BLOCK? SOURCE-OF` (the block a word was LOADed from: `dictionary.md`), `LOAD-ERROR` (where the last LOAD failed), `.ERROR` (THROW's texts) |
| the volume | `NEW-VOLUME VOLUME RANGE SET-RANGE STARTUP RECEIVE RECEIVED INSTALL` |
| files | `OPEN-FILE CREATE-FILE NEW-FILE CLOSE-FILE FLUSH-FILE READ-FILE WRITE-FILE READ-LINE WRITE-LINE FILE-SIZE FILE-POSITION REPOSITION-FILE RESIZE-FILE APPEND-FILE DELETE-FILE RENAME-FILE R/O W/O R/W BIN IN-PLACE SAVE-FILE LOAD-FILE INCLUDED INCLUDE CAT` (the vocabulary FILE, from the card: `source/file.fb`; its helpers: `ALSO FILE`) |
| directories | `DIR LS PWD CD CD.. MKDIR RMDIR RMTREE RM MV CP FIND-FILES FIND-TEXT UNDELETE CLEAN DF ADD-FILE ADD-SOURCE OPEN SET-SIZE DELETE RUN FREE-RANGE RECEIVE-FILE GET-FILE FILE-CRC SHOW PLAY UNZIP ZIP-LS .FORMATS` (from there too) |

**Text and graphics.** They are two layers. Each 8 x 8 block of the screen has a
character and 64 pixels, and the character's cell says what shows, its LAYER (bits
13 .. 12): 0 the text alone, 1 the graphics alone, 2 the graphics over the text, 3 the ink
over the graphics, the paper behind them. In 2 and 3 a pixel is mixed with what is
behind it by its colour's alpha (colour 0 is transparent; `ALPHA!`). The sprites are
in front of everything. Text and pixels are both kept, so switching a block back shows
what was there.

A character written brings its LAYER along: that of `COLOURS`, 0 unless `LAYER!` chose
another. So text written into a graphics block shows, and `CLS`, `PAGE` and a scrolling
text window make their rows text: **`CLS` first, then `GRAPHIC`**. A layer of text over a
picture:

    CLS GRAPHIC  3 LAYER!  S" GAME OVER" ... 0 LAYER!

Rows 0 .. 59 and columns 0 .. 79 are the screen's (the LAYERs scroll with the text, the
pixels do not; `T!` writes the row the screen shows, as `AT-XY` does); pixels are x 0 .. 639,
y 0 .. 479, one byte each, a colour of the palette. What lies outside is left out.

| word | stack | what |
|---|---|---|
| `CLS` | ( -- ) | all 60 rows of text blank, the cursor at the text window's top |
| `CLG` | ( -- ) | all the pixels in the paper colour |
| `T-ROW` `G-ROW` | ( row -- ) | a row of blocks text / graphics |
| `T-COL` `G-COL` | ( col -- ) | a column of blocks text / graphics |
| `T-XY` `G-XY` | ( col row -- ) | one block text / graphics (as `AT-XY`) |
| `TEXT` `GRAPHIC` | ( -- ) | every block text / graphics (4,800 cells) |
| `LAYER!` `LAYER@` | ( n -- ) ( -- n ) | what `EMIT` and `T!` write from now on has the LAYER n (0 .. 3); which it is |
| `LAYER-XY!` | ( n col row -- ) | one block gets the LAYER n, its character stays (`T-XY` is 0, `G-XY` 1) |
| `LAYER-XY@` | ( col row -- n ) | a block's LAYER (0 outside the screen) |
| `LAYER-ALL` | ( n -- ) | every block gets the LAYER n (`TEXT` is 0, `GRAPHIC` 1) |
| `T-WINDOW` | ( top rows -- ) | a stripe: those rows text and the text window (`TEXT-WINDOW`), every other row graphics |
| `T!` | ( c row col ink paper -- ) | a character in its colours (the font, the LAYER and BLINK of `COLOURS`) |
| `COLOURS` | ( -- a ) | the colours `EMIT` and `T!` write in: font + LAYER (`$1000` .. `$3000`) + BLINK (`$8000`), paper << 16, ink << 24 |
| `BLINK` `-BLINK` | ( -- ) | what `EMIT` and `T!` write from now on blinks, does not |
| `BLINK-RATE!` `BLINK-RATE@` | ( n -- ) ( -- n ) | blinking characters shown n frames, then hidden n (30 after reset: once a second; 0: no blinking); the cursor flashes at the same rate |
| `P!` | ( x y colour -- ) | a pixel |
| `P@` | ( x y -- colour ) | a pixel's colour (0 outside) |
| `P-HLINE` | ( x0 x1 y colour -- ) | a horizontal line |
| `P-VLINE` | ( x y0 y1 colour -- ) | a vertical line |
| `P-LINE` | ( x0 y0 x1 y1 colour -- ) | any line (Bresenham) |
| `P-RECT` | ( x y w h colour -- ) | a rectangle's outline: x y its top left corner, w h its size |
| `G-RECT` | ( x y w h colour -- ) | a filled rectangle (by the blitter, waited for; without one, a row at a time with `FILL`) |

    > 50 10 T-WINDOW  CLG                       // text in rows 50 .. 59, graphics above
    > 0 0 639 399 $76 P-LINE  0 639 200 $80 P-HLINE
    > 'A' 0 0 $76 0 T!                           // in row 0, which shows pixels now
    > 0 T-ROW                                    // ... so make it text

**The colours.** A colour's number is `$VH`: V the brightness (0 .. 11), H the hue (0
grey, 1 red, 3 orange, 4 yellow, 7 green, 9 cyan, 12 blue, 14 magenta; the table is in
`../computer/README.md`). V 7 is the pure colour, below it is darker, above it paler:
`$71` red, `$41` dark red, `$A1` pale red. `$B0` is white, `$0F` black, `$00`
transparent, `$01` .. `$0E` black shadows. `$C0` .. `$FF` are the 8 colours of LCARS in 8
shades each (192 + 8 c + s, s 7 the full colour). FORTH writes in `$76`. A program written
before 2026-12-31 (V 0 .. 15, `$F0` white): the table in `../computer/README.md`.

| word | stack | what |
|---|---|---|
| `PAL!` | ( x n -- ) | colour n is x, `$00BBGGRR`, solid |
| `ALPHA!` | ( a n -- ) | the alpha of colour n: 0 transparent .. 255 solid, for pixels with text behind them (LAYER 2 and 3) |
| `PAL-START` | ( n1 n2 -- ) | the colours n1 .. n2 - 1 as at the start (`0 256 PAL-START`: all) |
| `START-COLOUR` | ( n -- x ) | colour n as at the start, `$AABBGGRR` |
| `PALETTE` | ( -- a ) | the palette itself, a cell a colour, write only |

A half transparent blue box over a text:

    > 2 LAYER-ALL  CLG  128 $7B ALPHA!  40 40 200 100 $7B G-RECT

**The blitter** (`../display/blitter.v`, `../computer/README.md`) fills and copies
rectangles of bytes in the screen's region by itself: a rectangle is w bytes wide
(1 .. 1023), h rows high (1 .. 1023), its rows stride bytes apart (640 for the pixels,
320 for the text, a picture's width in `SPARE-RAM`). `BFILL BLIT BLIT-KEY` wait until
it has finished the one before, start it and go on at once: `BLIT-WAIT` before the
processor writes the bytes it works on. On a computer built without it (`BLIT=0`) the
same words work: the processor does the job at once, a row at a time (`(SOFT)`).
The apps use it: LCARS keeps what a pop-up covers in `SPARE-RAM` and scrolls its
panes, Entris and Grenchen move their tickers, Space Invaders draws its invaders,
the demo (block 1024) fills its text areas, and every `G-RECT`.

| word | stack | what |
|---|---|---|
| `BLIT?` | ( -- f ) | the blitter is there (not with `make board BLIT=0`) |
| `BLIT-WAIT` | ( -- ) | wait until it has finished (`PAUSE` meanwhile) |
| `BFILL` | ( a w h stride x -- ) | fill the rectangle at a with the pattern x: byte k of each aligned word gets byte k of x (a pixel colour c: `c $01010101 *`; a text cell: the cell) |
| `BLIT` | ( src dst w h sstride dstride -- ) | copy the rectangle at src to dst, from and to any bytes; dst above src and inside it (scrolling down or right): a row at a time from the last, waited for (the same stride then) |
| `BLIT-KEY` | ( src dst w h sstride dstride -- ) | the same, but the bytes 0 of src are transparent; src and dst must not overlap |
| `SPARE-RAM` | ( -- a ) | `$7DB000`: the region's free 147 KB after the pixels, for tiles and pictures (Space Invaders' images at its start, LCARS's `UNDER` in its last 76,800 bytes) |

    > SPARE-RAM 16 16 16 7 $01010101 * BFILL     // a 16 x 16 tile of colour 7, 16 bytes a row
    > SPARE-RAM PIXEL-RAM 100 640 * + 50 + 16 16 16 640 BLIT   // onto the screen at 50 100
    > PIXEL-RAM 640 + PIXEL-RAM 640 479 640 640 BLIT          // the pixels up a line

`SD-INFO` says what the card is:

    > SD-INFO
    SDHC/SDXC card, 15193 MB: 31116288 blocks of 512 bytes, 3889536 FORTH blocks of 4 KB
    maker 03, OEM SD, product SU16G, revision 8.0, serial 1A2B3C4D, made 2017-10

`SD-BLOCKS` ( -- u ) is the capacity in the card's blocks of 512 bytes (0: no card),
`BLOCKS` ( -- u ) in FORTH's blocks, `SD-CSD` and `SD-CID` ( -- addr ) the card's two
registers (16 bytes each, as the card sends them, the highest bits first), `SD-INIT`
( -- ior ) starts the card again (after it was changed).

Every block that is read is checked: the card sends a CRC16 behind its 512 bytes, which the
SPI hardware works out too (`../sdcard/sdcard.v`). When it is wrong, all that was asked
for is read again, three times at most; then the ior is 1 (`BLOCK` and the files: -33).
The other way too: `SD-INIT` tells the card to check what it gets (CMD59), every command
goes out with its CRC7 and every block with its CRC16, worked out while it is sent,
which takes no time. A block that the card refuses is written again, all of the
command's, three times at most; then the ior is 1 (the buffers and the files: -34).
`SD-ERRORS` ( -- addr ) counts both since `COLD`: `SD-ERRORS @ .` should show 0.

`SD-READ` and `SD-WRITE` ( addr lba -- ior ) move one 512-byte block of the card;
ior is 0 when it went well. `SD-READS` and `SD-WRITES` ( addr lba n -- ior ) move n of
them in one command (CMD18, CMD25), much faster: 1 MB is read in 0.5 s and written in
0.45 s, instead of 0.8 s and 6 s. `BLOCK` and `SAVE-BUFFERS` use them too. `SD-ERASE`
( lba n -- ior ) erases n blocks (4 MB in 20 ms; they read as 0 after it). `CRC32`
( a n -- u ) is zlib's. `FONT` ( n f -- ) puts the card's font n (from the range
`FONTS`) into font f (0 .. 7) of the font RAM: `1 1 FONT`, then a cell with 1 in its
byte 1 shows bold. `FONT-ADDR` ( f -- a ) is where font f is ($FFFF8000 + 2048 f).

**Source blocks.** A block of 4,096 bytes that holds FORTH text is a source block:

| bytes | what |
|---|---|
| 0 .. 3 | the magic word `$900DF00D` (little-endian: `0D F0 0D 90`) |
| 4 .. 35 | the title (`TITLE`) |
| 36 .. 39 | the next block: `LOAD` goes on there (`CHAIN`; 0 none) |
| 40 .. 43 | the shadow block, which documents this one (`SHADOW`, `DOC`; 0 none) |
| 44 .. 47 | the version: + 1 each time the block is written |
| 48 .. 51 | the CRC-32 of the text, written with it, checked when it is read |
| 52 .. 55 | last modified: when it was last written, the seconds since 2020-01-01 (the clock, `DAYS` × 86400 + `CLOCK`; put there with the version) |
| 56 | the type: 0 an ordinary block, 1 a part of a larger program, 2 a whole application, 3 a directory, 4 documentation (`BLOCK-TYPE!`) |
| 57 | the format, the language of the text: 0 FORTH, 1 Scheme (`BLOCK-FORMAT!`) |
| 58 | flags: bit 3, Scheme's `(save u)` wrote the block and may write over it (`lisp.md`); bits 0 .. 2 are planned (`memory.md`) |
| 59 .. 63 | not defined yet (0) |
| 64 .. 4095 | the text: 56 lines of 72 characters |

56 lines of 72 fit the screen (80 x 60): `LIST` shows the whole block at once, each
line after its number. `LOAD` and `LIST` take only source blocks (else `not a source
block`). `NEW-SOURCE` ( u -- ) makes block u a new source block (the magic, the header
0, the text blank), marked to be written, and makes it SCR; `LINE` ( n -- addr ) is
the address of line n (0 .. 55) of the block SCR. The errors: `block read error (no card?)` (-33), `block write error` (-34),
`invalid block number` (-35).

    1024 NEW-SOURCE                   // a new source block (SCR 1024)
    S" : HI 42 . ;" 0 LINE SWAP MOVE  S" hello" TITLE  FLUSH
    1024 LIST  1024 LOAD  HI          // 42

On the words for the header (all on the block SCR): `TITLE` ( addr n -- ), `CHAIN`
( u -- ), `SHADOW` ( u -- ); `DOC` ( u -- ) lists block u's shadow block, `INDEX`
( from to -- ) the source blocks from .. to, each with its title. `LIST` shows the
header in its first line: `[1024] hello  version 1` (and ` scheme` for a Scheme block). A block whose CRC does not match
the text is **damaged**: `LIST` and `LOAD` refuse it (`source block damaged (its
CRC)`).

**LOAD in a LOAD, and loading once.** `LOAD` keeps its block's buffer for it while it
interprets the text (`PINS`, `memory.md`): a block can `LOAD` others in the middle of
its text, and a program that reads blocks while it runs (LCARS's directories) does
not take it. Three `LOAD`s nest (the fourth buffer is left for `BLOCK`); deeper:
`LOADs nested too deep` (-275). `[IF] [ELSE] [THEN] [DEFINED] [UNDEFINED]` (FORTH
2012) choose text while loading; every app's block guards itself with them, so a
second `LOAD` does not compile it again, it only starts it:

    [DEFINED] INVADERS [IF] INVADERS \\S [THEN]     // loaded: started, the LOAD ends
    [UNDEFINED] CHESS [IF] BLK @ 2 + LOAD [THEN]  CHESS   // or: the rest once, then run

The skipped text is read word by word within one source: a block (all of it), an
`EVALUATE` string, a typed line.

**Types and the last change.** Each source block has a type (its kind, byte 56): 0 an
ordinary block, 1 a part of a larger program, 2 a whole application, 4 documentation
(3 is a directory block's; byte 57 is the format, 58 the flags). `2 BLOCK-TYPE!` sets it for the block
SCR (`F7` in the editor), `u BLOCK-TYPE@` gives it (-1: not a source block).

**The language.** The format (byte 57) says what the text is: 0 FORTH, 1 Scheme
(`lisp.md`). `LOAD` refuses a Scheme block (-278); Scheme reads it with `(load u)`, and
FORTH with `u SCM-LOAD` once the Scheme is loaded. `1 BLOCK-FORMAT!` makes block SCR a
Scheme block, `u BLOCK-FORMAT@` gives its format; on the PC, `tools/blocks.py` makes
Scheme blocks of a `.scm` file (or `@block ... lang=scheme`).

Writing a
block puts the time into it (last modified: the clock, so set it first with `TIME!`
and `DATE!` after a reset); `u MODIFIED@` gives it, `.STAMP` shows it. `from to n
TYPE-INDEX` lists the source blocks of type n (number, last modified, title), `from to
APPS` the applications:

    > 1024 2047 APPS
      1024  2026-11-28 21:30  graphics demo
      1040  2026-11-27 18:02  the game ok

**Source blocks from the PC.** Write the FORTH source on the PC as a text file of
blocks (`.fb`): a line `@block` starts a source block, `@shadow` its shadow block, the
lines after it are the text (56 lines of 72 characters at most):

    @block title="graphics demo" type=app
    // the words for the demo
    : BOX ( x y w h c -- ) ... ;
    @shadow
    BOX draws a box: x y its corner, w h its size, c its colour
    @block title="graphics demo 2" type=part
    ...

`make blocks FB=demo.fb FIRST=1024 PORT=COM4` makes `build/demo.blk` of it
(`tools/blocks.py`) and starts the terminal; type `1024 RECEIVE` on the board and the
file goes over the serial port into the blocks 1024, 1025, ...: each source block on an
even number, its shadow block after it (empty when there is no `@shadow`), each
`@block` going on (`next`) with the following one, the last with none. FIRST must be
the block given to RECEIVE. Writing them puts in the version, the CRC and the time
(last modified). The options: `title="..."`, `type=` `block` / `part` / `app` / `doc`
(0 / 1 / 2 / 4), `next=` `auto` / `0` / a number; `@shadow title="..."` (a shadow
block's type is 4, documentation). What was in those blocks
is overwritten.

**Only what changed, without typing.** For files that are on the card already, or new ones:

    make update LIST=1 PORT=COM4      what differs, nothing is sent
    make update PORT=COM4             all files of make card (CARD in the Makefile)
    make update FB=source/my.fb FIRST=4800 PORT=COM4      one file, a new one too

FORTH shows its prompt, no terminal is open; no RECEIVE. The blocks on the card are compared with the files
(their headers and CRCs, some 17 s for all), those that differ go over at 2,625,000 baud and are
read back and compared again: 38 blocks take 7 s, all in all. What FORTH has LOADed stays as it was:
`COLD`, then `LOAD`. A file is not sent, with a message, when blocks of it were edited on the board and are not in it
(`make fetch` first, below), when a block it needs holds other data than source text (`FORCE=1`
overwrites both), or when it reaches into the next file's blocks.

**Back from the board.** What LEDIT or EDIT changed is only on the card, until

    make fetch LIST=1 PORT=COM4       what differs, nothing is written
    make fetch PORT=COM4              the edited blocks into their files; then git diff
    make fetch FB=source/my.fb FIRST=4800 PORT=COM4       one file (made when it is not there)

FORTH shows its prompt, no terminal is open (`Ctrl-]` ends it); nothing is typed on the board. All files
of `make card` are looked at (`CARD` in the Makefile; about 15 s), but not `words.fb`, which is
generated. A block from the PC has version 1, each write on the board adds 1: so a block that differs is
*edited* (2 or more), or *older* on the board: the PC's file was changed and not sent. A block that is as
one of the file's last 30 commits has it is older too. Only the edited blocks are put into the
file (text, title, type, language, next; the shadow block too), and those the last one was `CHAIN`ed
to, u + 2 and so on (*new*). The comment in front and all other sections stay as they are.

A file stays as it is, with a message, when it has changes that are not committed, or when
other blocks of it are older on the board: send it first (`make update`), or `FORCE=1` takes the edited blocks
all the same. So commit, fetch, look at `git diff`, commit. A block changed on both sides is
the board's then: `git diff` shows what of the PC's went. A new program gets `.scm` for Scheme,
else `.fb`; to have it in every `make fetch` and `make card`, add it to `CARD`.

**The volume.** `S" mycard" NEW-VOLUME` writes block 0 (do it once, on a new card):
the name and the ranges (`memory.md`, the SD card):

    > VOLUME
    volume mycard (32 GB)                   startup 0
      BOOT              1        255
      FONTS           256        256
      SYSTEM          512        512
      SOURCE         1024    1047552
      DIR         1048576     421888
      DATA        1470464    6321280

SOURCE has 1047552 blocks (4 GB, about 1 million) on a card of 8 GB or more, the rest
from block 1048576 is DIR and DATA (a smaller card keeps SOURCE 1024 .. 65535, the
rest from 65536). DIR, the directory blocks, comes first: 1/16 of the rest (6.25 %),
in whole 4 MB (1024 blocks); DATA is what follows it. `RANGE SOURCE` (
-- u n ) gives a range, `700 10 SET-RANGE GAMES` adds one (or changes
it). `1024 STARTUP` makes `COLD` (and so every reset) load block 1024 (0: none); S2
held at reset skips it (`S2: no startup block`), and the loader then passes over the
flash and the card.

A card made by an older `NEW-VOLUME` has no `DIR`: `S" mycard" NEW-VOLUME` again lays
it out anew (only block 0 is written; the startup block is 0 again), or by hand: `RANGE
DATA` gives DATA, then e.g. `1048576 1024 SET-RANGE DIR` and `1049600 n SET-RANGE
DATA`.

**The system's blocks.** At every start COLD loads the first block of the range
SYSTEM (512), when it is a source block, before the startup block: `system block 512`.
`source/file.fb`, the vocabulary FILE (files and directories), goes there once: `make system
PORT=COM4`, then `512 RECEIVE` on the board. An error in it is shown and the startup
block still comes; S2 held at reset skips both.

**The boot image and the fonts go onto the card from FORTH**, over the serial port:
`INSTALL` takes an image (`send the image`, as the loader asks) into the range
`BOOT`, header and all: the loader boots it from the card from then on. `u RECEIVE`
puts an image's payload into blocks u, u + 1, ... (`256 RECEIVE`: the fonts). The PC
side is `boot_serial.py --terminal-only --send FILE`: it sends FILE whenever the board
asks (a file that is not an image gets a header of its own):

    make install PORT=COM4     // the terminal; type INSTALL: build/forth.img goes
    make fonts PORT=COM4       // the terminal; type 256 RECEIVE: fonts.bin goes

The errors: `no such range` (-260), `source block damaged (its CRC)` (-261), `no
volume (NEW-VOLUME makes one)` (-262), `bad image` (-263), `no shadow block` (-264).

`FRAMES` counts the display's frames (60 a second). It, the clock and every other word
that uses the hardware are in the vocabulary COMPUTER, which is searched after FORTH:
no `ALSO` needed (see Word lists).

**The clock.** The frame interrupt counts `JIFFIES` (the same as `FRAMES`: one each
vertical sync) and the time of day: `CLOCK-JIFFY` counts up to `VSYNC-RATE` (60, the
frames a second), then is 0 again and `CLOCK`, the seconds since midnight, goes on by 1
(0 again at 86400). COLD starts it at 00:00:00, or at the time of the DS3231 real-time clock when there is one (RTC-LOAD).
With the DS3231 the seconds come from its interrupt (vector 31, at each fall of its SQW):
the frame interrupt then only counts `CLOCK-JIFFY`, and waits at `VSYNC-RATE` - 1.
`TIME@` ( -- sec min hour ), `TIME!` ( sec min hour -- ) sets it (the second starts
then), `.TIME` shows it as hh:mm:ss. Another vertical sync rate:
`50 VSYNC-RATE !`.

**The timers.** Timer 0 interrupts every millisecond (vector 19): `MILLIS` counts the
milliseconds since COLD, `MS` ( n -- ) puts the task to sleep for n of them: the other
tasks run, and with none awake the processor `WAIT`s for an interrupt (`tasks.md`). `CPU-HZ` is the processor's clock (42,000,000), `CYCLES` its ticks so far.
Timer 1 is free for a program, polled: `T1-START` ( us -- ) a period, `T1?` whether
one has passed since it last asked, `T1-WAIT` waits for the next one (a loop that
runs at a steady rate), `T1-STOP`.

    > 500000 T1-START  : TICK 10 0 DO [CHAR] . EMIT T1-WAIT LOOP ;  TICK

**The performance counters** (`../cpu/perf.v`). The processor counts its ticks and
where they go: `STEPS` (an instruction went on), `MEMWAIT` (stage 4 held: a load, the
I/O, the store buffer; `SBWAIT` the part for the store buffer), `LUWAIT` (waiting for
a load just before), `EMPTY` (execute had nothing: after a jump, while fetch reads a
line), which add up to `TICKS`; and `JUMPS`, `LOADS`, `STORES`, `FORWARDS` (loads
answered by the store buffer or the stack cache). `PERF` ( xt -- ) runs a word and shows them, with the
ticks a step; `PERF-START`, `PERF-STOP`, `n PERF@`, `.PERF` by hand. They count the
whole machine, interrupts and other tasks too.

    > ' WORDS PERF
    > PERF-START 1300 LOAD PERF-STOP .PERF

**Buttons.** (The board's LEDs are gone: their pins are the interrupt inputs, `EXT@`
`EXT?` `EXT-MODE` `EXT-IRQ` `EXT-FILTER` `EXT-CTRL!`.) `BUTTONS@` the buttons
as they are (bit 0 S1, bit 1 S2), `BUTTON?` ( n -- f ) whether button n (1, 2) was
pressed since it last asked (debounced, remembered by the hardware). S1 is the board's
reset until `S1-BUTTON` makes it a button; `S1-RESET` makes it the reset again.

**The sound.** A speaker on the board's 2-pin header, the HDMI cable (the TV or the
monitor's speakers), or both: `SPEAKER SOUND-TO`, `HDMI SOUND-TO`, `SPEAKER HDMI OR
SOUND-TO` (`0 SOUND-TO`: none; `SOUND-OUT` holds it). COLD picks HDMI, or the speaker
while S2 is held as the computer starts (a monitor that takes only DVI: hold S2; S2
also skips the system and startup blocks). With HDMI the picture goes as HDMI instead
of DVI, from the next frame. `TONE` ( hz ms -- ) plays a
square wave made in the hardware and returns at once (`TONE?`: still sounding),
`NOTE` ( hz ms -- ) plays it and waits (hz 0: a rest), `BEEP` a short one; `LOUDNESS`
(0 .. 32767) is how loud. The sound is stereo (the speaker plays left and right
mixed). `SAMPLE` ( n -- ) puts one 16-bit sample for both channels into the queue
(it waits while 64 are waiting); after `STEREO`, `SAMPLE2` ( l r -- ) a left and a
right one (`MONO` back, as at COLD; `STEREO?`). At `SAMPLE-RATE` (46,875 a second,
48,000 with HDMI); `SOUND-ON` first,
`SOUND-OFF` stops it all.

    > 440 300 NOTE  0 100 NOTE  660 300 NOTE

**Long sounds** go through the two sample banks (`SAMPLE-RAM`, 512 stereo samples
each), which the kernel's handler (line 2, vector 18) refills from a ring in RAM:
`SND-START` ( a u -- ) gives it the ring (u bytes at a, a power of 2) and starts the
banks; `SND-PUT2` ( l r -- ) or `SND-PUT` ( x -- ) put samples into the ring and wait
(`PAUSE`) while it is full; `SND-WAIT` waits until all of it has been played,
`SND-STOP` ends it. While the ring is empty the banks play silence (`SND-UNDER` counts
it); `SND-ROOM`, `SND-EMPTY?` and `SND-VARS` show its state.

    > 65536 ALLOCATE THROW CONSTANT RING  RING 65536 SND-START
    > : SWEEP  48000 0 DO  I 64 AND IF 8000 ELSE -8000 THEN  0 SND-PUT2  LOOP ;
    > SWEEP SND-WAIT SND-STOP              // a second of a square wave, on the left

**The date.** `DAYS` is the date as the days since 2020-01-01 (0 at COLD); when the
clock goes from 23:59:59 to 00:00:00 the handler adds 1. `DATE@` ( -- day month year
), `DATE!` ( day month year -- ) sets it (the time stays), `.DATE` shows it as
yyyy-mm-dd, `TIME&DATE` ( -- sec min hour day month year ) gives both of the same
moment (as the standard's word). `DAYS>DATE` and `DATE>DAYS` convert (Gregorian
calendar, leap years as they are). `NOW` ( -- secs ) is a time stamp, the seconds since
2020-01-01 (DAYS × 86400 + CLOCK); `.STAMP` shows one as yyyy-mm-dd hh:mm:ss.

    > 0 45 20 TIME!  28 11 2026 DATE!  .DATE SPACE .TIME
    2026-11-28 20:45:00 ok

Julian dates, years before Christ, UTC, TT and sidereal time: **Time for astronomy**, below.

`FOR ... NEXT` runs its body n + 1 times, with `R@` the count going down to 0, as the processor's `NEXT` does.

## Files

FORTH's kernel knows only blocks; the vocabulary FILE (`source/file.fb`, loaded from the
range SYSTEM at every start) makes files and directories of them. It is made for an SD
card, and for files whose size is known when they are made:

- **DATA** holds the files' bytes and nothing else. A file of a known size gets its
  blocks in one row at once, so it is written and read in a few long commands and
  streams straight to the hardware. Files of 4 MB (the card's erase unit) and more begin
  at a whole 4 MB; smaller ones lie side by side in 4 MB of their own.
- **Nothing that is alive is written over.** Room is given out upwards, behind the last
  file; a file that is changed gets new blocks, and the old ones are the file until the
  new ones are complete (`CLOSE-FILE`). So power lost at any moment leaves the file as it
  was, or as it is new, never something between. (`IN-PLACE` is the exception.)
- **A file may grow at its end.** One that is written in its last MB keeps what is before
  it: only the end, 1 MB at most, usually much less, is copied and is then a further piece of the
  file. Pieces under 256 KB are joined the next time, so a log has about one for each
  256 KB. `CP` makes a copy in one piece, for `OPEN` (-282 otherwise).
- **DIR** holds a log. Each change (a file closed, deleted, renamed, a directory made) is
  one block of 4 KB, written behind the last one, round and round through 30 GB: no place
  of the card is written again and again. The table of all files is in memory: the first
  word that needs a file reads the log from its last checkpoint on (0.1 .. 0.4 s).

        > S" some text" SAVE-FILE note.txt       // a new file from memory, in one go
        > 12000 LOAD  TEDIT note.txt             // edit it (../gui/lcars: TEDIT; 10000 LOAD has it too)
        > CAT note.txt
        some text ok
        > MKDIR docs  MV note.txt docs/note.txt  CP docs/note.txt copy.txt
        > LOAD-FILE copy.txt                     // ( -- a u ) into memory; FREE it
        > RM copy.txt  UNDELETE copy.txt
        > CD docs  DIR

Paths are names with `/` between them, from the current directory or, starting with
`/`, from the root; `..` is the directory above. Names: up to 63 characters,
case-insensitive.

**The standard's words** (FORTH 2012, the File Access words) work as in the standard,
with an ior that is 0 or the code `THROW` knows. Up to 8 files can be open; each has a
buffer of 32 KB on the FORTH heap, transfers of 32 KB and more from a whole block of the
file go straight to the card. Files are up to 2 GB. `READ-LINE` reads about 0.9 MB
a second in lines of 60 characters, 1.3 MB in longer ones.

| word | |
|---|---|
| `NEW-FILE` ( size a n -- fileid ior ) | **a new file of a known size: the way to make one** |
| `CREATE-FILE` ( a n fam -- fileid ior ) | a new file of an unknown size: it grows by 4 MB at a time, what is too much is free again when it is closed. When another file was put behind it meanwhile it gets a further piece (`OPEN` then says so: -282; `READ-FILE` reads it all the same) |
| `OPEN-FILE` ( a n fam -- fileid ior ) | `R/O` `W/O` `R/W`; a file being written cannot be opened again (-280) |
| `IN-PLACE` ( fam -- fam' ) | `R/W IN-PLACE OPEN-FILE`: writes go over the old bytes at once, without a copy: for a large file of which little changes |
| `APPEND-FILE` ( a n -- fileid ior ) | a file to write on at its end, a new one if it is not there; some 25 ms for a few bytes more on a file of 8 MB (a change at its start, which copies it: 9 s); for logs and measurements: `S" log.txt" APPEND-FILE THROW  S" a line" 2 PICK WRITE-LINE THROW  CLOSE-FILE THROW` |
| `RESIZE-FILE` ( ud fileid -- ior ) | the open file gets that length: cut, or bytes 0 behind its end (no room: -271). It counts from `CLOSE-FILE` on, as what is written |
| `FLUSH-FILE` ( fileid -- ior ) | what was written counts from now on; the next write copies again (at the end of the file: only the end) |

A new file with the name of one that is there takes its place when it is closed. A name
is only once in a directory, files and directories alike, and a file still being written
has its name already: a second new file, a directory or an entry moved there is refused
(-280) until it is closed, and its directory is not empty for `RMDIR` and `RM`. `MKDIR`,
`MV`, `ADD-FILE`, `ADD-SOURCE` and `UNDELETE` never replace an entry (-268).
`INCLUDED` ( a n -- ) and `INCLUDE path` interpret a text file (some 5 ms, and 0.5 ms for a line of 13 words), `CAT path` shows it.
The Scheme reads and writes files, too, with its own ports: `lisp.md`, Files.

**Directories.** `DIR` shows the current directory, its directories first, then the files, both
sorted by name (small letters as large ones): name, kind, format, first block,
blocks, bytes, when it was written; a name of 20 characters or more has a line of its own, the
rest below it. `LS path` only the names of a directory, sorted too, in columns,
a directory's with `/` after it (`LS` alone: the current directory). `PWD` its path,
`CD path` (`CD /`, `CD ..`) and `CD..` change it. `MKDIR path` makes a directory, `RMDIR
path` takes an empty one away, `RMTREE path` one with all that is in it, at once and without asking
(not when a file in it is open: -280, then nothing is deleted; `UNDELETE` does not bring back what was in it), `RM path` a file or an empty directory, `DELETE path` a
file. `MV from to` gives an entry another name or another directory, `CP from to` copies a
file, or a directory with all that is in it: `to` must then be new (-268) and not in the directory
itself (-266), and there must be room for all of it (-271, before anything is copied). After an error or a Ctrl-C the unfinished copy is deleted again; it takes about 1 s for 1 MB. `FIND-FILES text` lists the paths of all files and directories on the card with the text in their names
(small letters as large ones), by name. `FIND-TEXT text` looks for the text (the rest of the line) in all text files
of the card (the kind text without DOCX and PDF, and programs that are text files; not in source blocks) and lists
each file's path and the lines with their numbers; about 0.9 MB a second. `DF` says how many files there are and how much room: behind all files, and in all, with the gaps between them.

**Back again, and tidy.** `UNDELETE path` brings back the file deleted last under that
path (or replaced: `MV` the new one away first), as long as its blocks were not used
again: while DATA is not full they are not, so until `CLEAN`. `CLEAN` moves small files
out of 4 MB pieces that are hardly used and erases the free pieces, which makes the card
ready for fast writes; after it there is no `UNDELETE` of what was deleted before. It is
never needed for room: when DATA has been given out up to its end, empty 4 MB pieces are
used again, then gaps.

**When the log is damaged.** A block of the log that is damaged or cannot be read does not
keep the other files away. In a checkpoint it does no harm: the one before it and the changes
since are read instead. If it was a change, a file may be missing or be there as it was
before: `DF` then says `changes were lost`, and `CLEAN` refuses (-284), because it would erase
the missing files' bytes for good. `ALSO FILE 0 FS-LOST ! PREVIOUS` allows it again. A Ctrl-C
waits while a change is being written.

`make test-files` tests all this on the PC (`tools/filetest.py`): a small FORTH in Python
runs the text of `source/file.fb` on a card that is only in the PC's memory, damages its
blocks, refuses writes, and switches the power off before each sector a change writes.
Afterwards the files must be as before the change or as after it. It also writes, appends and
cuts at random and compares each file with what it should be. Run it after every
change in `file.fb`; it takes about 45 seconds and never touches the board.

**Programs in source blocks** stay where they are, with their numbers for `LOAD`,
`BLOCK` and `LIST`; the directory only points at them: `u ADD-SOURCE` makes an entry for
the program from source block u: its title the name (spaces and `/` as `-`), its type the
kind, the blocks from u to the last of its chain with the shadow blocks. `RUN path` LOADs
a program's first block; a program that is a text file (`prog.fb`, `prog.scm`) it
`INCLUDE`s, or gives to the Scheme, which it loads first when needed. `u n len kind format ADD-FILE path` does it for any blocks (kind
-1: the kind and the format by the name's extension); `OPEN path` ( -- u n len kind
format ) gives an entry. `n kind FREE-RANGE` ( -- u ) finds n free blocks in a row: in
SOURCE for the kinds below 16, in DATA for the others.

**The programs of the card** are in two directories: `games` (the nine games) and `apps`
(`flo32-demo`, `Scheme`, `PWM`, `Entris-Banking`, `Grenchen`). `RUN games/Firefly`, or a
double-click in LCARS's FILES or BROWSE; LCARS comes back there when the program ends (not
after `PWM`, a driver: its words are used at the prompt).

`make card` makes both directories on a new card. On a card in use `make dirs PORT=COM4`
makes them, or adds what is missing: it sends no blocks and changes no entry that is
there. The list is `DIRS` in the `Makefile`; an entry is named by the title of the
program's first block, or by a name given after the block (`1900:PWM`), and counts all
its blocks (`ADD-SOURCE` counts only the chain: 2 for Chess and Scheme, whose first block
ends it).

**A card with the older directories** (before the log) keeps its entries: the first file
word takes them into the log. The old directory blocks stay as they are, not used any
more. After `NEW-VOLUME` type `COLD`, so that the new, empty volume is read. The table
is on the FORTH heap (32 KB and more): words that want that heap empty (`DICT-LIMIT!`,
`LISP-LIMIT!`, `NO-SCHEME`) want `ALSO FILE UNMOUNT PREVIOUS` first when files were used.

**Kinds and formats** (`.FORMATS` lists them; the extension in brackets):

| kind | | formats |
|---|---|---|
| 0 1 2 4 | source, part, app, doc | 0 FORTH (`.fb`, `.blk`: an app), 1 Scheme (`.scm`: an app; `RUN` SCM-LOADs it) |
| 3 | dir | 0 |
| 16 | text | 1 TXT, 2 UTF8, 3 MD, 4 DOC, 5 DOCX, 6 PDF, 7 HTML (HTM), 8 CSV, 9 RTF |
| 17 | image | 1 **PIX** (the flo32's own), 2 BMP, 3 PNG, 4 JPEG (JPG), 5 GIF |
| 18 | sound | 1 **PCM** (the flo32's own), 2 WAV, 3 MP3 |
| 19 | video | 1 **VID** (the flo32's own), 2 AVI, 3 MP4 |
| 20 | font | 1 FNT (the flo32's 8 x 8) |
| 21 | binary | 1 IMG (an flo32 image), 2 BIN, 3 ZIP; and every extension not in the table, format 0 |

Format 0 is always "not known". The flo32's own formats are what the hardware shows or
plays as they are. Of the PC's formats, `SHOW` reads BMP, PNG and JPEG, `PLAY` WAV and MP3; the others are
for keeping the files on the card (nothing decodes a GIF yet). `SHOW path` shows a PIX picture: 1,024 bytes of palette
(256 colours, as `PALETTE`), then the pixels, a byte each, row after row; its width and
height are the entry's (`320 200 SET-SIZE pic.pix`), the pixels go to the top left
corner, where the screen shows graphics (`GRAPHIC`). `PLAY path` plays a PCM sound:
16-bit samples, signed, the low byte first, at `SAMPLE-RATE`, stereo (left, right,
left, ...) when the entry's second cell is 2 (`48000 2 SET-SIZE song.pcm`); a key
or a click stops it. It goes through a ring of 64 KB and the banks (`SND-START`), so there
is no gap between the card's reads.

**BMP.** `SHOW` reads 1, 4 and 8 bits a pixel (with the file's palette) and 16, 24 and 32
bits, for which it makes a palette of 255 colours for the picture (median cut, with a
4 x 4 dither). A picture larger than 640 x 480 is made smaller to fit; packed ones (RLE)
are refused (-273). One of 640 x 480 with 24 bits takes 2.6 s, one of 2000 x 1500
(9 MB) about 8 s, most of it reading the card. `SHOW-FIRST` (FILE) holds an xt that runs when the
picture has been read, before it is drawn, which is then in the middle of the screen.

**PNG.** `SHOW` loads the decoder (`source/png.fb`, the blocks 5350 .. 5365) at the first PNG after COLD. It
reads all kinds: 1 to 16 bits a sample (of 16 the upper 8), grey, colours or a palette, with alpha or one
clear colour, interlaced or not. A grey picture up to 16 bits and one with a palette keep their colours, the
others get a palette of 255 as a BMP does, and a larger one is made smaller in the same way. What is clear shows
grey squares. Not looked at: gamma, colour profiles, the CRCs. A damaged file is refused (-273) before anything
is drawn. 640 x 480 takes 2.5 s, 100 x 67 0.6 s (0.03 s with a palette), 2000 x 1500 with 4.9 MB of noise
19 s: 5 s reading the card, 9 s unpacking. Of what is unpacked only the last 32 KB and two rows are
kept, so the size of a picture does not matter. All in whole numbers; the unpacker is a program of its own (`source/inflate.fb`), which ZIP uses too.

**JPEG.** `SHOW` loads the decoder (`source/jpeg.fb`, the blocks 5370 .. 5399) at the first JPEG after COLD. It
reads baseline JPEGs, what cameras and phones make, and progressive ones, common on web pages: grey, YCbCr or RGB,
with any sampling of the colours, with or without restart marks. A photo is turned as the camera held it (Exif). Not
read: CMYK, 12 bits and arithmetic codes (-273), as is a file that is damaged or cut off, before anything is drawn. A
picture larger than 640 x 480 is unpacked at a half, a quarter or an eighth of its size, whatever is just enough, each
pixel the mean of those it stands for; the rest as with a BMP. Colours get a palette of 255 as a BMP does, a grey one
keeps its 256 greys. 640 x 480 takes 2.2 s, 150 x 101 0.6 s, a photo of 12 megapixels (2.2 MB) 12.7 s, upright 8.7 s,
about 1.4 s of it reading the card. Most codes come from a table together with the zeros before the number and the
number itself, and when a picture is made smaller each number goes at once into the few sums that are needed.
Only one row of blocks is kept, so the size of a picture does not matter. All in whole numbers, those of libjpeg
(its `islow`): the pixels before the palette are the same, but colours of a quarter of the pixels, in a picture shown
at its full size, are repeated and not smoothed.

A **progressive** JPEG has its picture in about ten scans, each with a part of every block's numbers. All of them in
the memory at once would be 36 MB for 12 megapixels. So `source/jpegp.fb` (the blocks 5600 .. 5617, loaded for the
first such picture) reads the scans side by side, each with its own place in the file, 8 KB of it and its own tables,
and again keeps only one row of blocks: 0.3 MB of the FORTH heap for such a photo. JPEGs with a scan for each colour
come this way too. It takes longer: 640 x 480 4.2 s, 1300 x 980 9.9 s, 12 megapixels 34 s, upright 11 s (there most
scans are not needed).

**ZIP.** `UNZIP path` unpacks an archive with its directories into a directory with its name (`photos.zip`:
`photos`) in the current one; `ZIP-LS path` lists what is in it. Both load `source/zip.fb` the first time.
Files that are there already stay as they are, so `UNZIP` again goes on after a break (Ctrl-C). Nothing gets
out of that directory: `..` and a `/` in front are left out of the names. Sizes and CRCs are checked; a damaged file, one
with a password, one that is packed in another way than DEFLATE (rare) or has a name of over 63 characters
is named and left out, the others are unpacked. Not read (-273): ZIP64 (over 4 GB, over 65,535 files) and
archives in several parts. The files get the time they are unpacked at. 3.5 MB in 4 files take 6 s; 60 small
files 1.6 s. Archives that were copied to the card before FILE knew ZIP have no format there: `UNZIP`
takes them, BROWSE does not until they are copied (COPY). In a program: `ZIP-UNPACK` ( a n -- row n1 n2 ), `ZIP-TOTAL` ( fileid -- n u ).

**WAV.** `PLAY` reads samples of 8, 16, 24 and 32 bits, not packed, with 1 to 8 channels
(the first two are heard), at 1,000 to 200,000 a second: they are brought to `SAMPLE-RATE`
while it plays, on the straight line between two samples.

**MP3.** `PLAY` loads the decoder (`source/mp3.fb`, the blocks 5200 .. 5261, about half a second)
at the first MP3 after COLD. It plays MPEG 1, 2 and 2.5 layer III, mono and stereo, at a fixed
or variable bit rate; not layers I and II, nor the "free format" (-273). The sound is brought to
`SAMPLE-RATE` as a WAV's. Decoding takes 45 % (64 kbit/s, mono) to 91 % (320 kbit/s, stereo) of
the processor, reading the card included. The samples differ from a reference decoder's by less than 2 of 32,768
at most. A program uses the vocabulary `MP3`:

| word | |
|---|---|
| `MP3-USE` ( fileid -- ) | from this open file; not an MP3: the file is closed, THROW -273 |
| `MP3-FRAME` ( -- f ) | decodes a frame; false: there is none left |
| `MP3-OUT` ( -- ) | puts it into the sound ring (`SND-START` first; `SND-ROOM` tells the room: 4,000 are enough) |
| `MP3-SEEK` ( sample -- ) | on from there |
| `MP3-CLOSE` ( -- ) | closes the file |
| `M-RATE M-CH M-KBPS M-TOTAL M-DONE` | variables: the rate, the channels, kbit/s, the file's samples, those decoded |

The player with a list, a bar and a spectrum is LCARS's MUSIC, for MP3 and WAV (`../gui/lcars/README.md`).

**The FFT.** `5300 LOAD` (`source/fft.fb`, 40 ms, 18 KB of the dictionary) splits a row of samples into
its frequencies, in place, with integers only:

| word | |
|---|---|
| `FFT` ( a n -- ) | n complex numbers at a, a cell real and a cell imaginary each; n a power of 2 from 4 to 4096 (else -24). Number k of the result is the frequency k/n of the sample rate, those above n/2 the negative ones |
| `IFFT` ( a n -- ) | the way back, divided by n |
| `FFT-HANN` ( a n -- ) | the window of Hann, before `FFT` |
| `FFT-LINES` ( a n -- ) | after `FFT`: n/2 cells at a, how strong each line is (6 % too low to 2 % too high) |

The results are not made smaller: a value times n must stay below 2^31, so 16-bit samples with n = 1024
have 5 bits to spare, and with samples times 8 or 16 the result is more exact. The error is about
0.002 % of the largest line. 1,024 points take 7.8 ms, 4,096 47 ms; the window and the lines 0.9 ms each for
1,024. Two real rows go through at once, one as the real and one as the imaginary parts (left and right):
`FFT-LINES` adds their powers. The numbers are put in order with `RBIT`. An example is in `5300 DOC`.

**Fixed point.** `4900 LOAD` (`source/fixed.fb`) brings numbers with a fraction: a double, the high cell the
whole part, the low cell the fraction in 1/2^32, from -2^31 to 2^31 in steps of 0.00000000023. The
double words (`D+ D- DNEGATE DABS D2* D2/ D< D= 2@ 2! 2CONSTANT 2VARIABLE`) work on them as they are.

    > FIX 1.5 FIX -2.25 F* F.
    -3.375000000  ok
    > FIX 2 FSQRT F.
    1.414213562  ok

| word | |
|---|---|
| `F*` ( d1 d2 -- d ) | multiply; a product too large is not noticed |
| `F/` ( d1 d2 -- d ) | divide; by 0: THROW -10, too large: THROW -11 |
| `P*` ( d ud -- d' ) | times ud / 2^64, a factor below 1 with all 64 bits behind the point |
| `FSQRT` ( d -- d' ) | the square root; of a negative number: THROW -24 |
| `S>F` ( n -- d ), `F>S` ( d -- n ) | from a whole number, and to the nearest one |
| `FIX` ( "number" -- d ) | `FIX -2.25` at the prompt (not in a definition: `FIX -2.25 2CONSTANT name` before it) |
| `F.` ( d -- ), `(F.)` ( d n -- ) | prints it with 9 digits behind the point, with n (0 .. 9) and no space |

The results are cut off toward 0. The vocabulary FIXED has `UF* UP* UF/`, the same for unsigned numbers.

**Time for astronomy.** `4950 LOAD` (`source/astro.fb`) brings Julian dates, the Julian and the Gregorian
calendar, the time scales and sidereal time; it loads `fixed.fb` (4900) first. A moment is a Julian date, `jd`: a double, the high cell
the day, the low cell the fraction in 1/2^32 of a day (20 µs), so `D+ D- D< D=` work on it. An angle is a
cell, 2^32 the full circle (0.0003"), so it goes round by itself; a sidereal time is such an angle.
Years before Christ count as in astronomy: 1 BC is 0, 2 BC is -1.

    > 60 ZONE !  0 0 24 7 DMS>TURN LONGITUDE !      // the clock is UTC + 1 h; 7 deg 24' east
    > 0 0 12 47 DMS>TURN LATITUDE !  430 HEIGHT !     // 47 deg 12' north, 430 m above the sea
    > .ASTRO
    > 0 0 30 20 24 12 2027 DATE>JD LOCAL>UTC LST .HMS    // sidereal time, 24 December, 20:30
    > 0 9 45 6 HMS>TURN  0 58 42 16 DMS>TURN NEGATE      // Sirius in a catalogue (2000)
    > UTC@ J2000>DATE  2DUP UTC@ ALTAZ .ALTAZ            // where it stands now
    > DROP UTC@ LST>JD UTC>LOCAL .JD-DATE                // when it is next in the south

| word | |
|---|---|
| `DATE>JDN` ( day month year -- jdn ), `JDN>DATE` | the number of a day, and back; before `GREGORIAN` (a variable: 2299161, 1582-10-15) the Julian calendar |
| `DATE?` ( day month year -- f ) | there is such a day |
| `WEEKDAY` ( jdn -- n ), `.WEEKDAY`, `DAY-OF-YEAR` ( day month year -- n ) | 1 Monday .. 7 Sunday; 1 January is 1 |
| `DATE>JD` ( ms sec min hour day month year -- jd ), `JD>DATE` | a date and a time, and back; `0 TIME&DATE DATE>JD` is the clock's |
| `JDN>JD` ( ms jdn -- jd ), `JD>JDN` | the day and the ms since its midnight |
| `JD` ( "number" -- jd ), `.JD`, `.JD-DATE` | `JD 2451545.25` at the prompt (not in a definition); printed as a number, as a date |
| `JD>MJD MJD>JD` | the modified Julian date |
| `MS>JD` ( n -- d ), `MS+` ( jd n -- jd' ) | n milliseconds in days; n later (up to 24 days) |
| `UTC@` ( -- jd ) | now, to 1/60 s |
| `ZONE`, `LOCAL>UTC UTC>LOCAL` ( jd -- jd' ) | a variable, the minutes the clock is ahead of UTC (0 after the LOAD): 60 in central Europe, 120 in summer time. It does not change by itself |
| `UTC>TT TT>UTC UTC>TAI` ( jd -- jd' ) | terrestrial time, as the planets' positions need it, and atomic time |
| `TAI-UTC` ( jd -- s ), `TT-UTC` ( jd -- ms ) | the differences |
| `DUT1`, `UTC>UT1` ( jd -- jd' ) | a variable, UT1 - UTC in ms (IERS Bulletin A; 0: up to 0.9 s off) |
| `ERA GMST GAST` ( jd -- turn ) | the earth's rotation angle, Greenwich mean and apparent sidereal time; `jd` in UT1 |
| `LONGITUDE`, `LST` ( jd -- turn ) | a variable, a turn, east positive; local apparent sidereal time, `jd` in UTC |
| `LATITUDE`, `HEIGHT` | variables, the rest of the place: a turn, north positive; metres above sea level (both 0 after the LOAD). for `ALTAZ` |
| `PRESSURE`, `TEMPERATURE` | variables, the air for the refraction: hPa at sea level, as weather reports give it (1013 after the LOAD; 0: no refraction), and degrees Celsius outside (10) |
| `PARALLAX` | a variable, a turn: the horizontal parallax of what `ALTAZ` is asked for, 0 (after the LOAD) for stars, about 1 degree for the moon |
| `LST>JD` ( turn jd -- jd' ) | when a star with that right ascension is next in the south, from `jd` on |
| `HMS>TURN` ( ms sec min hour -- turn ), `DMS>TURN` ( ms sec min deg -- turn ) | and back: `TURN>HMS TURN>DMS`; west and south: `NEGATE` after it |
| `ALTAZ` ( ra dec jd -- alt az ), `.ALTAZ` ( alt az -- ) | where a star is seen from the place, with refraction and parallax: the altitude, the azimuth from north (0) by east (90); `ra`, `dec` of the date, `jd` in UTC |
| `REFRACTION` ( alt -- turn ) | how much the air lifts what is at the altitude `alt`, at `HEIGHT`; 0 from 1 degree below the horizon down |
| `J2000>DATE` ( ra dec jd -- ra' dec' ), `DATE>J2000` | a catalogue's position (equinox of 2000) as that of the date, and back |
| `.HMS .DMS` ( turn -- ) | hours; degrees from -180 to 180 |
| `.ASTRO` ( -- ) | now: local time, UTC, TT, JD, MJD, GMST, LST, the place |

From 1972 on `TT-UTC` is 32.184 s and the leap seconds (the last one 2017; a new one is a line more in
the table LEAPS), before it the polynomials of Espenak and Meeus (NASA) for TT - UT. After the last leap second
it stays as it is. Sidereal time is that of the IAU 2006, `GAST` with the six largest terms of the
nutation (right to about 0.005 s). `ALTAZ` is right to 0.1" for the `ra` and `dec` it gets, which are those of
the date: catalogues give them for 2000, 0.4 degrees off by 2027, and `J2000>DATE` brings them there with the
precession of the IAU 2006 (not with the nutation and the aberration, 0.01 degrees together, nor the star's proper motion). `ALTAZ` adds the
refraction by Saemundsson's formula (0.5 degrees at the horizon, where the real air is up to 0.1 degrees off it; 0.02 at 45) and the
parallax, from the place on the earth's ellipsoid and its height. `make test-time` tests it all on the PC (`tools/timetest.py`) against published
values (Meeus, SOFA) and the exact formulas.

A map of the sky with the sun, the moon and the planets is LCARS's ASTRO (`../gui/lcars/README.md`).

**Files from the PC, fast.** `make put FILE=song.mp3 TO=music PORT=COM4` brings a file, or a
directory with all in it, onto the card, about 210 KB a second (13 MB in a minute) and
of any size. FORTH shows its prompt and no terminal is open: the PC types the words itself. TO is
the directory on the card, without a `/` in front (MINGW64 would make a path of Windows of it);
it is made when it is not there. Spaces in names become `_`, names longer than 63 characters are cut.
Each file is read back and compared; one that is there already with the same contents is
left out, so a transfer that was stopped goes on when it is started again. Several at once:
`python tools/put.py --port COM4 --to music a.mp3 b.mp3 "Some Directory"`.

**Files to the PC.** `make get FILE=music/song.mp3 TO=C:/some/directory PORT=COM4` brings a file, or a
directory with all in it, from the card into a directory of the PC; `FILE=.` is all of the card.
`make get LIST=1` shows what is there, `make get LIST=1 FILE=music` only that directory. As with `make put` FORTH
shows its prompt, no terminal is open, and paths on the card have no `/` in front. Each piece has its CRC-32,
a file there already with the same contents is left out, and one with other contents stays as it is unless
`FORCE=1` is given. Files keep the time they have on the card. It takes 73 KB a second (3 MB in 41 s), a third of
`make put`: the board's USB bridge passes no more than about 84 KB a second to the PC and loses what is above,
so it runs at 807,692 baud. For all of a full card the adapter and `flo32card get` are faster. An app
in source blocks comes as these blocks (4 KB each); `make fetch` makes a `.fb` of them.

**A backup of the card in the board.** `make backup ZIP=C:/some/flo32.zip PORT=COM4` only reads the card and
makes a ZIP file of `flo32card` (`toolchain/README.md`): the volume block, the kernel, the fonts, the system blocks,
the programs up to block 32,768 (`UPTO=n`: another end), the list of all files, and what is in them but for
the music (MP3), which `MUSIC=1` takes too (hours). It takes some 6 minutes, and is read twice and compared before it gets its name; a file that
is there stays unless `FORCE=1` is given. `flo32card ls -c flo32.zip` shows the files in it. To put it
back (`flo32card restore`) the card has to be in an adapter.

The kernel's word for `make put` is `SERIAL-GET` ( u xt -- ior ): u bytes from the PC at 2,625,000 baud
(16 ticks a bit, the least the serial port does) in pieces of 128 KB, each with its CRC-32; a piece that
arrived wrong comes again, and `xt` ( a n -- ) takes each. `size GET-FILE path` (FILE)
writes them into a file, `FILE-CRC path` ( -- u ) gives a file's CRC-32. The protocol is in
`editor.fs`. No other task runs meanwhile. When the PC stops sending the board
gives up after some seconds (`the PC does not send`, -285), goes back to 115,200 baud, and the file is
not in the directory.

**Files from the PC, with the terminal.** `make file FILE=song.mp3 PORT=COM4` makes an image of any file
(`build/song.mp3.img`) and starts the terminal; type `0 RECEIVE-FILE song.mp3` and the
file goes into DATA behind the last file there (`u RECEIVE-FILE name`: into
blocks u, u + 1, ...), with a new entry in the directory, its kind and format by the
extension. The length is the image's payload, a multiple of 4 (`RECEIVED`); the file
goes through memory first, so it can be a few MB at most.

## Word lists and vocabularies

The search order and the word lists are FORTH 2012's: `CONTEXT` (8 cells) and
`#ORDER` the search order, `CURRENT` the word list new words go into, all in the
task's user area. COLD makes it `ONLY FORTH DEFINITIONS` (also when the
FORTH source in the kernel stopped with an error): `ONLY` is the minimum search order FORTH COMPUTER, so the
hardware's words are always found after FORTH's, and a word of FORTH with the same
name comes first. After the search order, whatever it is, ROOT is searched: it holds
the words to change the order, so `FORTH` or `ONLY FORTH` always gets you back. `VOCABULARY name` makes a word list with a name: `name` puts it
in place of the first of the search order, `ALSO` keeps the first twice so the next
vocabulary goes in front, `PREVIOUS` takes the first out again (not the last one),
`ORDER` shows it all. There are seven vocabularies (FILE from the card):

| vocabulary | what |
|---|---|
| **FORTH** | the kernel and everything else, the standard's variables too (`BASE STATE >IN BLK SCR`) |
| **COMPUTER** | the words that use the hardware: the screen (text, graphics, the text window), the SD card, the fonts, the frame counter, the clock and the date, and the device addresses as constants (`TEXT-RAM PIXEL-RAM UART-IO UART1-IO SD-IO BOARD-IO SOUND-IO IRQC-IO FLASH-IO KBD-IO TIMER-IO FONT-RAM VIDEO-IO PALETTE SAMPLE-RAM`); searched after FORTH (its word list: `COMPUTER-WORDLIST`, a chain of its own in `forth.s`) |
| **ROOT** | the search order's own words: `FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER WORDS GET-ORDER SET-ORDER FORTH-WORDLIST ROOT-WORDLIST`; always searched last, not part of `GET-ORDER` (`ORDER` shows it as `(ROOT)`) |
| **SYSTEM** | the system's own variables: `CONTEXT #ORDER CURRENT VOC-LINK` (its word list: `SYSTEM-WORDLIST`, a chain of its own in `forth.s`) |
| **EDITOR** | the block editor's own words, `ED-...` (`EDIT` itself is in FORTH) |
| **ASSEMBLER** | the assembler (`asm.fs`, `assembler.md`): the registers, the conditions, the instructions (`DUP, MOVR, LDR3, CBR, ...`); `CODE` and `[ASM` put it first in the search order, `END-CODE` and `ASM]` take it out again (`CODE` itself is in FORTH) |
| **FILE** | the file system's helpers (`MOUNT UNMOUNT PATH FIND E EXT>KIND ...`; `DIR`, `OPEN-FILE`, ... themselves are in FORTH); loaded from the card at every start (`source/file.fb`), not in the kernel |

COLD compiles `wordlists.fs`, `asm.fs` (which puts ASSEMBLER in front while it defines
it) and `editor.fs` with the search order SYSTEM FORTH COMPUTER, then makes it FORTH
COMPUTER:

    > ORDER
    search: FORTH COMPUTER (ROOT)
    definitions: FORTH  ok
    > ALSO EDITOR ORDER
    search: EDITOR FORTH COMPUTER (ROOT)
    definitions: FORTH  ok
    > WORDS            // the editor's words
    > PREVIOUS         // FORTH COMPUTER again
    > ALSO COMPUTER WORDS PREVIOUS   // the hardware's words
    > COMPUTER ORDER   // COMPUTER in place of FORTH: FORTH's words are not found ...
    search: COMPUTER COMPUTER (ROOT)
    definitions: FORTH  ok
    > ONLY FORTH       // ... but ROOT's are: back to FORTH COMPUTER
    > BOARD-IO 8 + @ . // TICKS
    > ALSO SYSTEM  #ORDER @ .  PREVIOUS

`WORDS` lists the first word list of the search order. A vocabulary of your own:
`VOCABULARY GAME  ALSO GAME DEFINITIONS ... PREVIOUS DEFINITIONS`. The errors:
`search-order overflow` (-49, more than 8), `search-order underflow` (-50).

## The block editor

`u EDIT` edits source block u on the whole screen: it makes every block text, the
text window all 60 rows, and gives the screen back as it found it when it ends
(`SCREEN-SAVE`, `SCREEN-RESTORE`). It works on a copy of the block: nothing goes to
the card until F2. A block that is not a source block starts blank (F2 makes it one:
what was in it is lost).

**Shadow blocks.** Source blocks are even, shadow blocks odd: block u's shadow block
is mostly u + 1. A new even block starts with u + 1 as its shadow block; F11 sets
another one. A block with none (0) still has one for F10: an even block u + 1, an odd
block u - 1, the source block it documents (row 58 then shows `source` instead of
`shadow`). F10 goes to the shadow block and back, the cursor on the same line and
column; Page Up and Page Down step by 2, so they stay with the source blocks (or the
shadow blocks).

```
 BLOCK      12  TITLE graphics demo                       NEXT      14 CHANGED
    .....+....1....+....2....+....3....+....4....+....5....+....6....+....7..
 0 |// the words for the demo                                                |
 1 |: BOX ( x y w h c -- ) ...                                               |
   ...
55 |                                                                         |
 INS   1:12  v   3  shadow    13  app   forth   modified 2026-11-28 21:30
1Title 2Save 3Rest 4Next 5+Ln 6-Ln 7Type 9Lang 10Shadow 11Shad# 12Exit PgUp/Dn
```

| row | what |
|---|---|
| 0 | the block, its title (32 characters, edited in place), the block `LOAD` goes on with (`CHAIN`), CHANGED while there are changes not written |
| 1 | a ruler over the 72 columns; the cursor's column marked |
| 2 .. 57 | the 56 lines, their numbers on the left (the cursor's marked), between two bars |
| 58 | insert or overwrite, the cursor's line:column, the block's version, its shadow block (a shadow block: `source` and its source block), its type (`block`, `part`, `app`, `doc`), its language (`forth`, `scheme`: the format, `lisp.md`); on the right a message (until the next key), or when the block was last written |
| 59 | the function keys |

| key | what |
|---|---|
| F1 | the title or the text (also Up on line 0, Down or Enter in the title) |
| F2 | write the block onto the card (its version + 1, its CRC) |
| F3 | restore: the block as it is on the card, the changes lost |
| F4 | the next block: the number typed in row 58, Enter (it starts with the one there is: a digit replaces it, Backspace edits it; 0: none; Esc: no change) |
| F5, F6 | insert a blank line at the cursor (the last line must be blank), delete the cursor's line |
| F7 | the block's type: ordinary, part, application, documentation, ordinary again |
| F9 | the block's language: FORTH or Scheme (the format byte: `LOAD` takes FORTH, Scheme's `(load u)` Scheme) |
| Page Up, Page Down | the block 2 before, 2 after (not while there are changes: F2 or F3 first) |
| Insert | insert or overwrite |
| F10 | go to the shadow block, from a shadow block back to its source block; the cursor stays on its line and column (not while there are changes) |
| F11 | set the shadow block (as F4; it starts with the one there is, with none an even block's u + 1) |
| F12 | exit (with changes not written: press it twice) |
| arrows, Home, End | move: End after the line's last character |
| Backspace, Delete | the character left of the cursor, at it |
| Enter, Tab | the next line's start, the next multiple of 8 |

The editor draws on the screen only (not on the serial port), but the keys can come
from the keyboard or from the terminal (`make term`).

## Sprites and the mouse

32 sprites of 16 x 16 pixels (`../display/sprites.v`), 32 patterns of 16 x 16 colour
numbers (0 transparent; pattern 31 is the mouse's arrow after `MOUSE-ON`). A program
with more images than patterns keeps them in its memory, 256 bytes each, and copies
the ones it shows with `PATTERN!` when they change (Lunar Lander does so for its 47). A pattern is written with `PATTERN-PIXEL!`, `PATTERN-FILL`,
`PATTERN!` (256 bytes from memory) or `GRAB` (16 x 16 pixels of the graphics):

```
0 0 16 16 0 G-RECT  2 2 12 12 113 G-RECT  5 5 6 6 116 G-RECT  // red, yellow (in PIXEL-RAM,
0 0 5 GRAB                       // shown or not) into pattern 5
100 80 5 1 SPRITE                // sprite 1 shows it at 100 80
S-X2 S-Y2 OR 1 SPRITE-SET        // twice as big
: FLY  300 0 DO  I 80 1 SPRITE-XY!  FRAME-WAIT  LOOP ;   FLY
COLLISIONS . .                   // who touched what (bit n: sprite n)
```

The hardware takes the sprite table in the vertical blank, so whatever a program
writes between two `FRAME-WAIT`s shows in one frame.

`MOUSE-ON` follows the mouse: the frame interrupt (vector 17) adds its movement to
`MOUSE-X` and `MOUSE-Y`, keeps them on the screen, sums the wheel (`MOUSE-WHEEL`) and
counts each button's presses, and moves sprite 0, an arrow, to the pointer. Then:

```
MOUSE@ . . .                     // x y buttons
: CLICKS  BEGIN 0 MOUSE-CLICK? IF MOUSE-CELL SWAP . . CR THEN  KEY? UNTIL ;
: WHEEL   BEGIN MOUSE-WHEEL? ?DUP IF . THEN  KEY? UNTIL ;
```

`MOUSE-WHEEL? ( -- n )` gives the wheel's clicks one by one: 1 up (away from you), -1
down, 0 no more. `WHEEL-KEY ( -- x )` gives steps as codes like a key's, `K-WHEEL-UP` and
`K-WHEEL-DOWN` (0: none), for a program that waits for a key or the mouse (`EDIT`, LCARS): the
first click after a rest of 200 ms (`WHEEL-REST`), then every second one (`WHEEL-DIV`), since
some mice send more than one for a notch. `3 WHEEL-DIV !` makes the wheel slower, `1 WHEEL-DIV !` gives
every click. `WHEEL-SKIP` forgets what was turned before. In `EDIT` the wheel moves the cursor 3
lines.

`MOUSE-POINTER ( p hx hy -- )` makes pattern p the pointer, its pixel hx hy the hot
spot; `MOUSE-HIDE`, `MOUSE-SHOW`, `MOUSE-OFF`.

## Not yet

- a second terminal (a `TERMINAL` with its own `'KEY` / `'EMIT`, its own dictionary)
- the card's waits (a write can take up to a second) do not `PAUSE` yet
- other keyboard layouts (the table `kbd_table` at the end of `forth.s`)
- the PC's card tool (`flo32card`, `../toolchain/README.md`) puts a whole backup onto a card, but
  no single files (`make put` does, over the serial port; `make get` brings them back)
- the simulation's card (`../sdcard/sd_model.v`) does not know the commands for many
  blocks yet (CMD12, 13, 18, 23, 25, 32, 33, 38): `BLOCK` fails there
- `SHOW` at a place other than the top left corner; decoders for JPEG and GIF
