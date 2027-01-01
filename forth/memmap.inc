; memmap.inc - the memory of the flo32 FORTH machine (see memory.md, tasks.md)
;
;   .include "memmap.inc"
;
; Two registers are reserved for the whole system:
;   r30 = GP = GLOBALS + $80   the system's variables: LDR3 / STR3 T, r30, G_...
;   r31 = UP = the task + $80  the running task's user area: LDR3 / STR3 T, r31, U_...
; With the $80 bias the 8-bit offset (-128 .. 127) reaches the first 256 bytes.

; ---------------------------------------------------------------- the image
LOAD        = $0                ; the vector table (VEC = 0), then the kernel
DICT_END    = $200000           ; the dictionary grows from the kernel's end up to here
HEAP0       = $200000           ; the FORTH heap (ALLOCATE, FREE, RESIZE): HEAP0 .. LHEAP0
LHEAP0      = $570000           ; the Lisp heap (CONS: L, HLIM; Scheme's two spaces):
                                ; LHEAP0 .. HEAP_END. COLD's split; LISP-LIMIT! moves it
HEAP_END    = $770000
HEAP_MAGIC  = $A110CA7E         ; the FORTH heap: the second cell of each block's header

; ---------------------------------------------------------------- the system area
; 64 KB at a fixed address right below the screen, not in the image: COLD clears and
; fills it. Its layout is the same at any address: only SYSTEM would change.
;
; The cache (2-way, 8 KB, ../cache/cache.v) puts addresses that are equal mod 4 KB into
; the same set of 2 lines. So the parts used all the time sit in sets of their own
; (2026-12-15), mod 4 KB, and leave the other way of the set to code:
;   $000 - $0FF   the globals around GP            (sets   0 ..  15)
;   $A00 - $AFF   OPERATOR's user area around UP   (sets 160 .. 175)
;   $FFC down     OPERATOR's parameter stack       (sets 255 down)
;   $BFC down     OPERATOR's return stack          (sets 191 down)
;   $DFC down     the interrupts' parameter stack  (sets 223 down)
;   $3FC down     the interrupts' return stack     (sets  63 down)
; (until 2026-12-15 OPERATOR's user area was at SYSTEM + $1000, with the globals in the
; same sets, and the empty ends of three stacks were in one set: $FFC)
SYSTEM      = $770000
GLOBALS     = SYSTEM + $0000    ; the system's variables (all tasks), 1 KB
GP_BASE     = GLOBALS + $80     ; r30
INQ         = SYSTEM + $0400    ; the input queue (serial port and keyboard), 1024 bytes
INQ_SIZE    = 1024
OUTQ        = SYSTEM + $0800    ; the serial port's output queue, 1024 bytes
OUTQ_SIZE   = 1024
DRIVERS     = SYSTEM + $0C00    ; the drivers' state (keyboard, screen), 1 KB
OPERATOR    = SYSTEM + $1A00    ; OPERATOR's user area (below), 512 bytes (its TIB, WORD,
                                ; HOLD and PAD are at SYSTEM + $1200 .. $19FF, below)
LEAVES      = SYSTEM + $2000    ; the LEAVE stack of the compiler: 64 cells
PEEP_TAB    = SYSTEM + $2100    ; which words the compiler's peephole may know (peep_init),
                                ; 256 bytes, made by COLD
BUFS        = SYSTEM + $2200    ; the block buffers: NBUF of 4 KB
NBUF        = 4
BTAB        = SYSTEM + $6200    ; for each buffer: its block (-1: none), changed (8 bytes)
CRC_TAB     = SYSTEM + $6220    ; the CRC-32's table (256 words), made by COLD
C16_TAB     = SYSTEM + $7400    ; the SD card's CRC16's table (256 halfwords), made by COLD
PINS        = SYSTEM + $6620    ; for each buffer: the LOADs reading its text (a word)
SNDVARS     = SYSTEM + $6630    ; the sound's ring for its banks (SND_..., irq_sound), 32 bytes
SBUF        = SYSTEM + $6650    ; S" while interpreting: the strings, one behind the other
SBUF_SIZE   = 1024              ; (SBUF_AT), round and round
FREE0       = SYSTEM + $6A50    ; free, 400 bytes (up to S1VARS)
S1VARS      = SYSTEM + $6BE0    ; the second serial port's state (S1_...), 32 bytes
S1Q         = SYSTEM + $6C00    ; the second serial port's receive queue, 1024 bytes
S1Q_SIZE    = 1024              ; (the same size as INQ: its index is round with G_QMASK)
; the interrupts' stacks (the second bank: iPSP, iRSP), 2 KB each; COLD sets them and
; their limits. A device's handler runs on them (I = 1), never on a task's stacks.
I_RSTACK    = SYSTEM + $7000    ; the interrupts' return stack: 256 cells (to I_R0)
I_PSTACK    = SYSTEM + $7800    ; the interrupts' parameter stack: 384 cells (to I_S0)
I_R0        = SYSTEM + $73FC    ; iRSP when empty (mod 4 KB $3FC: see above)
I_S0        = SYSTEM + $7DFC    ; iPSP when empty (mod 4 KB $DFC)

; the drivers' state (DRIVERS, G_DRV): only the keyboard's handler uses it
D_PREV      = 0                 ; the last report's six key codes (8 bytes)
D_LOCKS     = 8                 ; the lock keys, as LEDS: bit 0 Num Lock, 1 Caps Lock,
                                ; 2 Scroll Lock (COLD: Num Lock on)

D_NEW       = 48                ; the report just read (8 bytes)
D_S1        = 56                ; S1VARS: the second serial port's state (below)
D_BRKPOS    = 60                ; the input queue's index after the last Ctrl-C

; the second serial port's state (S1VARS, reached through D_S1; UART1-..., editor.fs):
; irq_uart1 puts what comes into S1Q
S1_IO       = 0                 ; $FFFF_0100 its registers (UART1-IO)
S1_QB       = 4                 ; S1Q: the queue's address
S1_HEAD     = 8                 ; the handler writes here
S1_TAIL     = 12                ; UART1-KEY reads here
S1_LOST     = 16                ; UART1-LOST: the bytes lost, the queue full

; the sound's ring (SNDVARS; SND-START, SND-PUT, ... in editor.fs): irq_sound refills
; the sample memory's banks from it
SND_BUF     = 0                 ; the ring's address (a cell boundary)
SND_MASK    = 4                 ; its size in bytes - 1 (the size a power of 2)
SND_HEAD    = 8                 ; SND-PUT writes the next sample here (a byte offset)
SND_TAIL    = 12                ; irq_sound reads the next sample here
SND_UNDER   = 16                ; samples played as silence: the ring was empty
; the mouse: followed by the frame interrupt while D_MOUSE is not 0 (editor.fs: MOUSE-ON)
D_MOUSE     = 12                ; bit 0: followed, bit 1: sprite 0 is the pointer
D_MX        = 16                ; MOUSE-X: 0 .. D_XMAX
D_MY        = 20                ; MOUSE-Y: 0 .. D_YMAX
D_MBTN      = 24                ; the buttons now: bit 0 left, 1 right, 2 middle
D_MWHEEL    = 28                ; the wheel's clicks, summed
D_HOTX      = 32                ; the pointer's hot spot: the pixel of its pattern at
D_HOTY      = 36                ;   MOUSE-X MOUSE-Y
D_XMAX      = 40                ; 639
D_YMAX      = 44                ; 479
D_CLICKS    = $60               ; three cells: the presses of each button, counted
; the keyboard's auto-repeat (irq_kbd sets the key, timer 0's handler repeats it)
D_RKEY      = $6C               ; the key code held down and repeating, 0 none
D_RMOD      = $70               ; the modifiers of the last report
D_RCNT      = $74               ; ms until the next repeat
D_RDELAY    = $78               ; KEY-DELAY: ms before the first repeat (0: no repeat)
D_RRATE     = $7C               ; KEY-RATE: ms between repeats
SD_CSD      = DRIVERS + $40     ; the card's CSD (16 bytes, as it sends them)
SD_CID      = DRIVERS + $50     ; its CID (16 bytes)
                                ; DRIVERS + $60 .. $6B: D_CLICKS (the mouse)
                                ; DRIVERS + $6C .. $7F: the keyboard's auto-repeat

; ---------------------------------------------------------------- OPERATOR
; the terminal task that runs the interpreter after COLD; its stacks are the big ones
OP_UP       = OPERATOR + $80    ; r31 while OPERATOR runs
OP_TIB      = SYSTEM + $1200    ; 1 KB (a pasted line may be long)
OP_TIB_SIZE = 1024
OP_WORD     = SYSTEM + $1600    ; 256 bytes
OP_HOLD     = SYSTEM + $1800    ; HLD grows down from here (from SYSTEM + $1700)
OP_PAD      = SYSTEM + $1800    ; 512 bytes
OP_PAD_SIZE = 512

OP_RSTACK   = SYSTEM + $8000    ; the return stack: 15 KB, 3840 cells (to OP_R0)
OP_PSTACK   = SYSTEM + $C000    ; the parameter stack: 16 KB, 4096 cells
OP_R0       = SYSTEM + $BBFC    ; RSP when empty (mod 4 KB $BFC: see above)
OP_S0       = SYSTEM + $FFFC    ; PSP when empty (mod 4 KB $FFC)

; ---------------------------------------------------------------- every task
USER_SIZE   = 512               ; the user area: 128 cells
RS_HEADROOM = 64 * 4            ; words below RSPL, for INTR / EXC (an exception runs on
                                ; the running task's return stack)
; a task area for TASK / TERMINAL (in the dictionary), the defaults
TERM_BUFS   = 1024              ; TERMINAL only: TIB 256, WORD 256, HOLD 256, PAD 256
TASK_RS     = 1024              ; return stack, 256 cells (64 of them headroom)
TASK_PS     = 1024              ; parameter stack, 256 cells

; ---------------------------------------------------------------- the SD card
; (the fonts: the range FONTS, font n in the card's blocks 8 * first + 4n ..)
BLK_LBA     = 0                 ; FORTH's block u (4 KB): the card's blocks BLK_LBA + 8u ..
BLK_SIZE    = 4096              ; + 7, as many as the card holds (its CSD)
BLK_SHIFT   = 3                 ; the card's blocks (512 bytes) in one: 1 << BLK_SHIFT
; a source block: a header of 64 bytes, then 56 lines of 72 characters (4,032 bytes)
SRC_MAGIC   = $900DF00D         ; the header's first word (bytes 0D F0 0D 90): a source block
SRC_HEAD    = 64                ; the header's size
SRC_COLS    = 72
SRC_ROWS    = 56
SRC_TITLE   = 4                 ; the header: the title (32 characters, INDEX shows it)
SRC_TLEN    = 32
SRC_NEXT    = 36                ; the block LOAD goes on with (CHAIN), 0 none
SRC_SHADOW  = 40                ; the block that documents this one (SHADOW, DOC), 0 none
SRC_VERSION = 44                ; + 1 each time it is written (0: never, no CRC)
SRC_CRC     = 48                ; the CRC-32 of the text, as it was written
SRC_TIME    = 52                ; last modified: written then, the seconds since 2020-01-01
SRC_KIND    = 56                ; a byte, the kind: 0 an ordinary block, 1 a part of a larger
                                ; program, 2 a whole application (APPS finds them), 3 a
                                ; directory, 4 documentation; 16 .. data (source/file.fb)
SRC_TYPE    = SRC_KIND          ; (its old name)
SRC_FORMAT  = 57                ; a byte, the format within the kind (0: not known)
SRC_SCHEME  = 1                 ; the format of Scheme text (lisp.md): LOAD refuses it,
                                ; Scheme's (load u) reads it; 0: FORTH
SRC_FLAGS   = 58                ; a byte: bit 0 read-only, bit 1 hidden, bit 2 system
                                ; 59 .. 63 free
; a directory block (source/file.fb): the header of a source block with DIR_MAGIC (+4 its
; name, +36 its next block, +40 the directory above: 0 the root, +56 the kind 3), then
; 63 entries of DIR_ENTRY bytes; the kernel writes and checks its CRC as a source block's
DIR_MAGIC   = $900DF11E         ; its first word
DIR_ENTRY   = 64                ; an entry: +0 the name (32 characters, 0: free), +32 the
DIR_ENTRIES = 63                ;   first block, +36 how many, +40 the length in bytes, +44
                                ;   added (seconds since 2020), +48 kind, +49 format,
                                ;   +50 flags, +52 +56 two cells for the kind, +60 free

; the volume block: FORTH's block 0 describes the card
VOL_MAGIC   = $900DCA4D         ; its first word
VOL_VERSION = 4                 ; the layout's version: 2 (1: no DIR, no VOL_ROOT)
VOL_STARTUP = 8                 ; the block COLD loads (0 none; S2 held: none)
VOL_ROOT    = 12                ; the root directory's block (0: none yet; FILE)
VOL_NAME    = 16                ; the card's name (32 characters)
VOL_RANGES  = 64                ; the ranges: 16 bytes each, up to a name that is 0:
VOL_ENTRY   = 16                ;   +0 the name (8 characters, capitals, spaces after),
                                ;   +8 the first block, +12 how many
FONT_BLOCK  = 256               ; the fonts without a volume (or a range FONTS)
SD_SLOW     = 52 << 8           ; the card's CTRL: DIV 52, 396 kHz (to start it)

; ---------------------------------------------------------------- the screen
TEXT        = $780000           ; 60 rows of 80 cells
TEXT_END    = TEXT + 60 * 80 * 4
PIXELS      = $790000           ; 480 lines of 640 bytes
V_SCROLL    = $38               ; the video unit's SCROLL: TOP, ROWS << 8, OFFSET << 16
V_BLINK     = $3C               ; the video unit's BLINK: RATE (frames shown, then hidden), bit 8 HIDDEN
BLINK       = $8000             ; a text cell's (and COLOURS') bit 15: the character blinks
FLASH       = $4000             ; bit 14: ink and paper swap while blinking characters are shown (the cursor)
LAYERS      = $3000             ; bits 13..12, the LAYER: 0 text, 1 graphics, 2 graphics over text (mixed by the alpha), 3 ink over graphics
FONTRAM     = $FFFF8000         ; fonts 0 .. 7 at FONTRAM + 2048 * f; 0 Latin-1, 1 .. 2 PETSCII, 3 the book's, 4 .. 7 blank, free
INK_GREEN   = $76               ; $55FF00, the PET's green
PAPER_BLACK = 0

; ---------------------------------------------------------------- the globals (r30)
G_INHEAD    = $00 - $80         ; the input queue: the handlers write here
G_INTAIL    = $04 - $80         ; KEY reads here
G_OUTHEAD   = $08 - $80         ; the output queue: EMIT writes here
G_OUTTAIL   = $0C - $80         ; the handler reads here
G_INWAIT    = $10 - $80         ; the task (UP) asleep in KEY: woken by the input handlers
G_OUTWAIT   = $14 - $80         ; the task asleep in EMIT (queue full): woken by TX
G_COL       = $18 - $80         ; the cursor
G_ROW       = $1C - $80
G_COLOURS   = $20 - $80         ; font (+ LAYER, BLINK), paper, ink (the text cell's bytes 1..3)
G_FRAMES    = $24 - $80         ; counted by the frame interrupt (vector 17)
G_TICKS     = $28 - $80         ; MILLIS: the ms since COLD, counted by timer 0 (vector 19)
G_HEAP      = $2C - $80         ; the start of the free memory
G_DICTEND   = $30 - $80
G_BOOTED    = $34 - $80         ; r1 of the loader: 1 flash, 2 card, 3 serial port
G_BRKT      = $38 - $80         ; Ctrl-C: ms until the break (1: now), 0: none asked for
G_SCREEN    = $3C - $80         ; facility: the task that owns the screen, 0 = free
G_SERIAL    = $40 - $80         ; facility: the serial port's output
G_KEYS      = $44 - $80         ; facility: the input
; constants COLD puts here, so the handlers reach them with one LDR3 (they keep T and
; S as they are: no LIT)
G_UART      = $48 - $80         ; $FFFF_0000 the serial port
G_IRQC      = $4C - $80         ; $FFFF_0400 the interrupt controller
G_VIDEO     = $50 - $80         ; $FFFF_C000 the video registers
G_KBD       = $54 - $80         ; $FFFF_0600 the keyboard and the mouse
G_INQB      = $58 - $80         ; INQ: the input queue's address
G_OUTQB     = $5C - $80         ; OUTQ
G_QMASK     = $60 - $80         ; 1023: a queue index, round
G_DRV       = $64 - $80         ; DRIVERS: the drivers' state
; the compiler (only OPERATOR compiles)
G_LAST      = $68 - $80         ; the xt of the newest header (IMMEDIATE, RECURSE, ;)
G_LSP       = $6C - $80         ; the LEAVE stack (LEAVES), at compile time
G_CALLAT    = $70 - $80         ; the last call compiled: its address ...
G_CALLEND   = $74 - $80         ; ... HERE right after it ...
G_CALLXT    = $78 - $80         ; ... and the word it calls (; makes it a jump)
G_LABEL     = $7C - $80         ; the last place a branch goes to (no tail call there)
; the terminal and the errors
G_CRLF      = $80 - $80         ; ACCEPT ended at a CR: an LF right after it is skipped
G_CURSOR    = $84 - $80         ; the cursor is shown (KEY waits)
G_ERRADDR   = $88 - $80         ; the word the error is about (its name) ...
G_ERRLEN    = $8C - $80         ; ... and its length
G_ABORTMSG  = $90 - $80         ; ABORT": the message (a counted string)
G_EXCPC     = $94 - $80         ; an exception: where it happened
G_BOARD     = $98 - $80         ; $FFFF_0200 the board: BUTTONS, TICKS, CTRL
G_KTAB      = $9C - $80         ; the keyboard's table (key codes to characters)
; the SD card and the blocks
G_SD        = $A0 - $80         ; $FFFF_0B00 the card
G_SDHC      = $A4 - $80         ; the card: -1 not started, 0 byte addresses (SDSC), 1 blocks
G_BNEXT     = $A8 - $80         ; the buffer to be taken next (round)
G_BCUR      = $AC - $80         ; the buffer of the last BLOCK / BUFFER (UPDATE)
G_SCR       = $B0 - $80         ; SCR: the block LIST showed last
G_BLK       = $B4 - $80         ; BLK: the block LOAD interprets (0: none)
G_SDBLKS    = $B8 - $80         ; the card's capacity in blocks of 512 bytes (0: not known)
; the text window (TEXT-WINDOW): rows WTOP .. WTOP + WROWS - 1 scroll, by the video
; unit's SCROLL register: row r of the window shows the text of row
; WTOP + (r - WTOP + WOFF) mod WROWS
G_WTOP      = $BC - $80         ; its first row (0 .. 59)
G_WROWS     = $C0 - $80         ; its rows (1 .. 60 - WTOP)
G_WOFF      = $C4 - $80         ; how far it has scrolled (0 .. WROWS - 1)
G_KSPEC     = $C8 - $80         ; the keyboard's escape sequences (kbd_special)
; the time of day clock, counted by the frame interrupt (FRAMES = JIFFIES counts too)
G_JIFFY     = $CC - $80         ; CLOCK-JIFFY: the jiffies into this second (0 .. VRATE - 1)
G_CLOCK     = $D0 - $80         ; CLOCK: the seconds since midnight (0 .. 86399)
G_VRATE     = $D4 - $80         ; VSYNC-RATE: the frames a second (60), a second's jiffies
G_DAY       = $D8 - $80         ; 86400, the seconds of a day (for the handler: no LIT)
G_DAYS      = $DC - $80         ; DAYS: the date, the days since 2020-01-01 (+ 1 at midnight)
G_BRKTO     = $E0 - $80         ; the task the break goes to, 0 not decided yet
G_PSTATE    = $E4 - $80         ; 0 no PAUSE since the Ctrl-C, 1 in PAUSE, 2 out of it
G_BRKMS     = $E8 - $80         ; BREAK-MS: a program has so many ms to read the Ctrl-C (0:
                                ; no break key)
G_TIMER     = $EC - $80         ; $FFFF_0700 the timers (for timer 0's handler)
G_T0ACK     = $F0 - $80         ; $303: T0CTRL with F and OVR cleared, EN and IE kept
G_RECVLEN   = $F4 - $80         ; RECEIVED: the length of the last RECEIVE's payload
G_RTC       = $F8 - $80         ; CLOCK-RTC: 0, the clock counts VSYNC-RATE jiffies a second;
                                ; else $FFFF_0900 (the real-time clock's I2C bus): a second
                                ; at each fall of the DS3231's SQW (its interrupt, vector
                                ; 31), set by RTC-LOAD
G_I2C       = $FC - $80         ; $FFFF_0900 the real-time clock's I2C bus (for its handler)
; beyond GP's reach (only FORTH uses them, by their addresses); COLD clears them too
GUI_CODE    = GLOBALS + $100    ; GUI-CODE: the GUI that runs now, by its code (0: none)
GUI_XT      = GLOBALS + $104    ; GUI-XT: the xt that starts the GUI loaded last (0: none)
LISP_HEAP   = GLOBALS + $108    ; LISP-HEAP: the Lisp heap's start = the FORTH heap's end
SRC_LOG_P   = GLOBALS + $10C    ; where LOAD writes which block is compiled where (editor.fs,
                                ; SRC-LOG; 0: nowhere): src_note in forth.s
; the compiler's peephole (forth.s, c_peep; only OPERATOR compiles): the last literal
; and the last comparison compiled, so the word after them can fuse with them
PEEP        = GLOBALS + $110    ; its base (LDA a register, then LDR3 / STR3 P_...)
P_LITAT     = 0                 ; the last literal: where its DUP is ...
P_LITEND    = 4                 ; ... HERE right after it (0: none) ...
P_LITVAL    = 8                 ; ... and its value
P_CMPAT     = 12                ; the last comparison: where it starts ...
P_CMPEND    = 16                ; ... HERE right after it (0: none) ...
P_CMPCC     = 20                ; ... the condition under which its flag is true ...
P_CMPN      = 24                ; ... 0: it compares S and T (CMP); 1: T and P_CMPV (CMPI2)
P_CMPV      = 28
; (2026-12-20) pops and pushes that cancel (c_pair, p_pop). The record above holds any
; word's push, not only a literal: P_LITXT tells which
P_LITOP     = 32                ; the pop of S that was taken back for it (its opcode, 1
                                ; byte, at P_LITAT; 0: none): taking it back puts it back
P_LITXT     = 36                ; 0: a literal; else the xt of the primitive compiled
P_POPEND    = 40                ; HERE right after a 1-byte pop of S (0: none) ...
P_POPOP     = 44                ; ... its opcode (DROP, NIP, ADD, SUB, AND, OR, XOR)
INLINE_MAX  = GLOBALS + $140    ; INLINE-MAX: ; marks a colon word of at most so many bytes
                                ; of code to be inlined (COLD: 15, the most; 0: none)
LERR_BLK    = GLOBALS + $144    ; LOAD-ERROR: the block whose text the last LOAD ended in with
                                ; an error (0: none) ...
LERR_IN     = GLOBALS + $148    ; ... and >IN there (0: not known)
UNCL_FWD    = GLOBALS + $14C    ; UNCLOSED: how many IF, WHILE of the definition wait for
                                ; their THEN (REPEAT, ELSE) ...
UNCL_BACK   = GLOBALS + $150    ; ... BEGIN, DO, ?DO, FOR for theirs: ; wants both 0
SBUF_AT     = GLOBALS + $158    ; S": where in SBUF the next string goes
LERR_EIN    = GLOBALS + $154    ; >IN in the text of the last EVALUATE that an error ended
; the SD card's blocks being read or written (sd_tries in forth.s), for another try
SD_RD       = GLOBALS + $160    ; its base (LDA a register, then LDR3 / STR3 RD_...)
RD_CMD      = 0                 ; CMD17, CMD18 (many blocks), CMD24, CMD25 (many)
RD_LBA      = 4                 ; the first block
RD_TO       = 8                 ; where to, or where from
RD_N        = 12                ; how many
RD_TRIES    = 16                ; tries left
RD_ERRS     = 20                ; SD-ERRORS: how often a CRC was wrong
; the kernel's word lists: NTHREADS cells each, the newest word of every thread (0: none);
; a name's thread is (length + first + last character) mod 32 (name_thread in forth.s,
; tools/heads.py). COLD copies them from wl_init (forth.s), in this order
NTHREADS    = 32
WL_FORTH    = GLOBALS + $180    ; FORTH-WORDLIST
WL_COMPUTER = GLOBALS + $200    ; COMPUTER-WORDLIST
WL_SYSTEM   = GLOBALS + $280    ; SYSTEM-WORDLIST
WL_ROOT     = GLOBALS + $300    ; ROOT-WORDLIST, searched last

; ---------------------------------------------------------------- the user area (r31)
; the scheduler's cells first: PAUSE uses them
U_STATUS    = $00 - $80         ; 0 asleep, 1 awake
U_LINK      = $04 - $80         ; the next task's UP (a ring)
U_SPSAVE    = $08 - $80         ; PSP while not running (T, S pushed below it)
U_RPSAVE    = $0C - $80         ; RSP while not running (R pushed below it)
U_FPSAVE    = $10 - $80         ; FP
U_PSPL      = $14 - $80         ; the task's stack limits, loaded by PAUSE
U_PSPH      = $18 - $80
U_RSPL      = $1C - $80
U_RSPH      = $20 - $80
U_S0        = $24 - $80         ; PSP when empty
U_R0        = $28 - $80         ; RSP when empty
; the interpreter's cells
U_BASE      = $2C - $80
U_STATE     = $30 - $80         ; 0 interpreting, -1 compiling
U_DP        = $34 - $80         ; HERE
U_IN        = $38 - $80         ; >IN
U_NTIB      = $3C - $80         ; #TIB
U_TIB       = $40 - $80         ; 'TIB: the address of the task's TIB
U_SOURCEID  = $44 - $80         ; 0 the user (TIB), -1 a string (EVALUATE)
U_SOURCE    = $48 - $80         ; 'SOURCE: the address of the input
U_NSOURCE   = $4C - $80         ; #SOURCE: its length
U_HLD       = $50 - $80
U_HOLD      = $54 - $80         ; 'HOLD: where HLD starts (<#)
U_WORD      = $58 - $80         ; 'WORD: the buffer of WORD
U_PAD       = $5C - $80         ; 'PAD
U_HANDLER   = $60 - $80         ; CATCH / THROW
U_CURRENT   = $64 - $80
U_NORDER    = $68 - $80         ; #ORDER
U_CONTEXT   = $6C - $80         ; the search order, 8 cells ($6C .. $8B)
U_KEY       = $8C - $80         ; 'KEY:  the task's KEY  (vectored, for more terminals later)
U_EMIT      = $90 - $80         ; 'EMIT: the task's EMIT
U_NAME      = $94 - $80         ; the task's name (its header), for .TASKS
U_LSP       = $98 - $80         ; LSP while not running (PAUSE saves and loads it)
U_LSPL      = $9C - $80         ; the task's LSPL, LSPH (PAUSE saves and loads them:
U_LSPH      = $A0 - $80         ;   a program sets the registers, L-STACK in Scheme)
U_L0        = $A4 - $80         ; the Lisp stack's empty end (0: the task has none)
U_LSTACK    = $A8 - $80         ; the Lisp stack's memory from ALLOCATE (LISP-STACK; 0:
                                ; none, or not from the heap): KILL FREEs it
U_MS        = $AC - $80         ; MS: the milliseconds the task still sleeps (0: no
                                ; wait). Timer 0 counts it down and WAKEs the task at 0
U_NOBRK     = $B0 - $80         ; BREAK-OFF: not 0, a break waits (THROW: 0)
U_FREE      = $B4 - $80         ; from here: USER variables (USER allots them)

; ---------------------------------------------------------------- the header cell
; at xt - 4 (dictionary.md): LEN 31..27, INL 26..23, LINK 22..4, FLAGS 3..0
H_LEN_SHIFT = 27                ; the name's length, 0 .. 31
H_INL_SHIFT = 23                ; inline this many bytes (0: call)
H_INL_MASK  = $0F << 23
H_LINK_MASK = $7FFFF0           ; the next older word's xt
F_IMMEDIATE = 1
F_COMPILE   = 2                 ; compile only
F_HIDDEN    = 4                 ; being defined: not found
F_CREATED   = 8                 ; a body at xt + 16
BODY        = 16                ; >BODY: xt + BODY
NAME_MAX    = 31
