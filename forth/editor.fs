// editor.fs: words written in FORTH, part of the kernel. The kernel holds this text
// (.incbin in forth.s, after wordlists.fs and asm.fs) and COLD compiles it (EVALUATE)
// before the banner. The word lists (VOCABULARY ALSO ONLY ORDER ...) are in
// wordlists.fs, the assembler (CODE, [ASM ... ASM], the vocabulary ASSEMBLER) in
// asm.fs: both are there already.
//
//   [IF] [ELSE] [THEN] [DEFINED] [UNDEFINED]   conditional text (FORTH 2012)
//   PERF-START PERF-STOP PERF@ .PERF PERF   the processor's performance counters
//   TIME@ TIME! .TIME   the time of day clock (CLOCK, counted by the frame interrupt)
//   DATE@ DATE! .DATE TIME&DATE   the date (DAYS, + 1 at midnight); NOW .STAMP a time
//               stamp, the seconds since 2020-01-01
//   RTC-LOAD RTC@ RTC! .RTC I2C-...   the real-time clock (a DS3231 on I2C) that keeps
//               the time while the board is off; EEC@ EEC! EE-READ EE-WRITE its EEPROM
//   BLOCK-TYPE! BLOCK-FORMAT! MODIFIED@ TYPE-INDEX APPS   a source block's type, its
//               language: FORTH or Scheme, and its last change
//   P-RECT G-RECT   a rectangle's outline, a filled rectangle
//   BLIT? BLIT-WAIT BFILL BLIT BLIT-KEY   the blitter (../display/blitter.v): it fills
//               and copies rectangles in the screen's region by itself
//   SPRITE SPRITE-XY! PATTERN GRAB ...   the 32 sprites (sprites.v); MOUSE-ON MOUSE@ ...
//               the mouse, sprite 0 its pointer
//   D. D.R D>S DMAX DMIN 2CONSTANT 2VARIABLE VALUE TO CASE OF ENDOF ENDCASE   the
//               doubles' printing, values, CASE (FORTH 2012)
//   EKEY ( -- x )   a key: a character 0 .. 255, or a key without one (K-UP, K-F1, ..)
//   EDIT ( u -- )   the block editor: source block u on the whole screen
//   ALLOCATE FREE RESIZE .MEMORY   the FORTH heap (FORTH-HEAP .. LISP-HEAP)
//   SERIAL-GET UART-READ   the fast transfer from the PC, 2,625,000 baud (tools/put.py)
//   TASK TERMINAL ACTIVATE HALT KILL .TASKS ...   the tasks (tasks.md), their areas
//               from the FORTH heap
//
// The directories (DIR, CD, MKDIR, ADD-FILE, ...) are not here: source/file.fb, the
// vocabulary FILE, on the card (the range SYSTEM; COLD loads it).
//
// EDIT is in the FORTH vocabulary, the editor's own words (ED-...) in EDITOR: ALSO
// EDITOR finds them. VOC-LINK is in SYSTEM, with the kernel's system variables
// (CONTEXT, #ORDER, CURRENT): ALSO SYSTEM finds them. The words that use the hardware
// (the screen, the SD card, the fonts, the frame counter and the clock, the device
// addresses) are in COMPUTER, which is searched after FORTH. The words of the search
// order itself, FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER GET-ORDER SET-ORDER, are in
// ROOT, which is always searched last (wordlists.fs). Everything else here is in FORTH.
// COLD compiles this with the search order SYSTEM FORTH COMPUTER, then makes it FORTH
// COMPUTER.
//
// Every word has a comment line in front of it, "// NAME ( stack ) what it does":
// tools/reference.py makes reference.md of them. Comments: // to the end of a line.

DECIMAL

// ================================================================ [IF] [DEFINED]
// Conditional text (FORTH 2012): [IF] .. [ELSE] .. [THEN] interprets one part or the
// other, also while compiling; they nest. The skipped text is only parsed, a word at
// a time, within the input of the [IF]: a block (all of it), an EVALUATE string, a
// line typed (not on to the next line). An app's block guards itself with them, so
// a second LOAD only starts it:
//     [UNDEFINED] INVADERS [IF] BLK @ 2 + LOAD [THEN]  INVADERS

// C-UPPER ( c -- c' ) a small letter as a capital, any other character as it is
: C-UPPER ( c -- c' )  DUP [CHAR] a [CHAR] z 1+ WITHIN IF 32 - THEN ;
// SAME-NAME? ( a1 n1 a2 n2 -- f ) the two words are the same, small and capital
// letters alike
: SAME-NAME? ( a1 n1 a2 n2 -- f )
    ROT OVER <> IF DROP 2DROP FALSE EXIT THEN
    0 ?DO
        OVER I + C@ C-UPPER  OVER I + C@ C-UPPER <> IF 2DROP FALSE UNLOOP EXIT THEN
    LOOP 2DROP TRUE ;
// (SKIP) ( -- ) the input skipped up to the [ELSE] or [THEN] of this [IF] (the ones
// of [IF]s in between skipped with them), or to its end
: (SKIP) ( -- )
    1 BEGIN  PARSE-NAME DUP WHILE
        2DUP S" [IF]" SAME-NAME? IF 2DROP 1+ ELSE
        2DUP S" [ELSE]" SAME-NAME? IF 2DROP DUP 1 = IF DROP EXIT THEN ELSE
        S" [THEN]" SAME-NAME? IF 1- DUP 0= IF DROP EXIT THEN THEN
        THEN THEN
    REPEAT 2DROP DROP ;
// [IF] ( f -- ) false: the text skipped up to its [ELSE] (then interpreted from there)
// or its [THEN]; true: the text interpreted (an [ELSE] then skips to the [THEN])
: [IF] ( f -- )  0= IF (SKIP) THEN ; IMMEDIATE
// [ELSE] ( -- ) the end of [IF]'s true part: the text skipped up to its [THEN]
: [ELSE] ( -- )  (SKIP) ; IMMEDIATE
// [THEN] ( -- ) the end of the [IF]: nothing to do
: [THEN] ( -- ) ; IMMEDIATE
// [DEFINED] ( "name" -- f ) name is found in the search order
: [DEFINED] ( "name" -- f )  BL WORD FIND NIP 0<> ; IMMEDIATE
// [UNDEFINED] ( "name" -- f ) name is not found in the search order
: [UNDEFINED] ( "name" -- f )  BL WORD FIND NIP 0= ; IMMEDIATE

// ================================================================ doubles, VALUE, CASE
// The double-cell words beyond the kernel's (D+ .. DU<, UM+ M+: forth.s), VALUE and
// TO, 2CONSTANT 2VARIABLE, and CASE .. OF .. ENDOF .. ENDCASE (FORTH 2012). A double
// is lo hi, hi on top. (:NONAME is the kernel's.)

// D>S ( d -- n ) a double as a single (its low cell)
: D>S ( d -- n )  DROP ;
// DMAX ( d1 d2 -- d ) the larger double (signed)
: DMAX ( d1 d2 -- d )  2OVER 2OVER D< IF 2SWAP THEN 2DROP ;
// DMIN ( d1 d2 -- d ) the smaller double (signed)
: DMIN ( d1 d2 -- d )  2OVER 2OVER D< 0= IF 2SWAP THEN 2DROP ;
// D. ( d -- ) print a signed double and a space
: D. ( d -- )  TUCK DABS <# #S ROT SIGN #> TYPE SPACE ;
// D.R ( d n -- ) print a signed double right-aligned in n columns
: D.R ( d n -- )  >R TUCK DABS <# #S ROT SIGN #>  R> OVER - SPACES TYPE ;
// 2CONSTANT ( x1 x2 "name" -- ) name gives x1 x2 (a double: d 2CONSTANT name)
: 2CONSTANT ( x1 x2 "name" -- )  CREATE , ,  DOES> 2@ ;
// 2VARIABLE ( "name" -- ) name gives the address of two cells, 0 (for 2@ 2!)
: 2VARIABLE ( "name" -- )  CREATE 0 , 0 , ;
// VALUE ( x "name" -- ) name gives x; x TO name changes it
: VALUE ( x "name" -- )  CREATE ,  DOES> @ ;
// TO ( x "name" -- ) the VALUE name is x from now on (compiled: when the word runs)
: TO ( x "name" -- )
    ' >BODY  STATE @ IF POSTPONE LITERAL POSTPONE ! ELSE ! THEN ; IMMEDIATE
// CASE ( -- 0 ) the start of a CASE .. ENDCASE (compiling)
: CASE ( -- 0 )  0 ; IMMEDIATE
// OF ( -- orig ) at run time ( x1 x2 -- | x1 ): x1 = x2: both dropped, the part up to
// ENDOF runs; else x1 stays, on to the next OF
: OF ( -- orig )  POSTPONE OVER POSTPONE = POSTPONE IF POSTPONE DROP ; IMMEDIATE
// ENDOF ( orig -- orig' ) the end of an OF's part: on after the ENDCASE
: ENDOF ( orig -- orig' )  POSTPONE ELSE ; IMMEDIATE
// ENDCASE ( 0 orig .. -- ) at run time ( x -- ): the end of the CASE; x (no OF
// matched) dropped
: ENDCASE ( 0 orig .. -- )
    POSTPONE DROP  BEGIN ?DUP WHILE POSTPONE THEN REPEAT ; IMMEDIATE

// ================================================================ the hardware
// From here to the source blocks: the vocabulary COMPUTER. The device addresses
// (../computer/README.md has their registers), then the clock, the rectangles, the
// sprites and the mouse.
COMPUTER-WORDLIST SET-CURRENT          // the hardware's words into COMPUTER

// TEXT-RAM ( -- a ) the text: 60 rows of 80 cells, row r column c at TEXT-RAM +
// (80 r + c) * 4 (write-through: what is stored there shows)
$780000 CONSTANT TEXT-RAM
// PIXEL-RAM ( -- a ) the pixels: 480 lines of 640 bytes, x y at PIXEL-RAM + 640 y + x
$790000 CONSTANT PIXEL-RAM
// UART-IO ( -- a ) the serial port: +0 DATA, +4 STATUS, +8 DIV, +12 CTRL
$FFFF0000 CONSTANT UART-IO
// UART1-IO ( -- a ) the second serial port (RX pin 20, TX pin 26): +0 DATA, +4 STATUS,
// +8 DIV, +12 CTRL
$FFFF0100 CONSTANT UART1-IO
// SD-IO ( -- a ) the microSD card: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE
$FFFF0B00 CONSTANT SD-IO
// BOARD-IO ( -- a ) the board: +4 BUTTONS (bit 0 S1, bit 1 S2), +8 TICKS, +12 CTRL
// (the buttons' interrupts)
$FFFF0200 CONSTANT BOARD-IO
// SOUND-IO ( -- a ) the sound: +0 DATA, +4 STATUS, +8 CTRL (bit 0 the speaker, bit 4
// HDMI, bit 5 stereo), +12 DIV, +16 TONE, +20 LEN, +24 BSTATUS, +28 BLEN, +32 READY,
// +36 VOL
$FFFF0300 CONSTANT SOUND-IO
// IRQC-IO ( -- a ) the interrupt controller: +0 PENDING, +4 MASK, +8 NUMBER, +12 ISR /
// EOI
$FFFF0400 CONSTANT IRQC-IO
// IRQ-ON ( line -- ) let interrupt line 0 .. 15 interrupt (its MASK bit 1; the device
// must enable its interrupt too). The lines: 0 display line, 1 frame, 2 sound, 3 timer
// 0, 4 Ethernet, 6 serial port, 7 input 0, 8 second serial port, 9 input 1, 10
// keyboard, 11 input 2, 12 timer 1, 13 input 3, 14 buttons, 15 real-time clock
: IRQ-ON ( line -- )  1 SWAP 15 AND LSHIFT  IRQC-IO 4 + DUP >R @ OR  R> ! ;
// IRQ-OFF ( line -- ) keep interrupt line 0 .. 15 from interrupting (its MASK bit 0);
// the device still asks (PENDING)
: IRQ-OFF ( line -- )  1 SWAP 15 AND LSHIFT INVERT  IRQC-IO 4 + DUP >R @ AND  R> ! ;
// FLASH-IO ( -- a ) the SPI flash: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE
$FFFF0500 CONSTANT FLASH-IO
// EXT-IO ( -- a ) the four interrupt inputs (LED0 .. LED3's pins): +0 PINS, +4 FLAGS,
// +8 CTRL (4 bits per input k at 4k: EN, LEVEL, POL, FILTER)
$FFFF0A00 CONSTANT EXT-IO
// KBD-IO ( -- a ) the keyboard and the mouse: +0 STATUS, +4 KEYS0, +8 KEYS1, +12 MOUSE,
// +16 BUTTONS, +20 LEDS, +24 CTRL
$FFFF0600 CONSTANT KBD-IO
// KEY-DELAY ( -- a ) Variable: the ms a key is held before it repeats (500 at COLD; 0:
// no repeat). The kernel's keyboard handler and timer 0 keep it in DRIVERS + $78.
$770C78 CONSTANT KEY-DELAY
// KEY-RATE ( -- a ) Variable: the ms between the repeats of a held key (33 at COLD:
// 30 a second)
$770C7C CONSTANT KEY-RATE
// TIMER-IO ( -- a ) the two timers: +0 T0CTRL, +4 T0PERIOD, +8 T0COUNT, +16 T1CTRL,
// +20 T1PERIOD, +24 T1COUNT, +32 FREQ
$FFFF0700 CONSTANT TIMER-IO
// FONT-RAM ( -- a ) the font RAM: fonts 0 .. 7, 2 KB each, font f at FONT-RAM + 2048 f
// (4 .. 7 blank at the start, free for programs)
$FFFF8000 CONSTANT FONT-RAM
// FONT-ADDR ( f -- a ) the address of font f (0 .. 7) in the font RAM: FONT-RAM + 2048 f
: FONT-ADDR ( f -- a )  7 AND 11 LSHIFT  FONT-RAM + ;
// VIDEO-IO ( -- a ) the video registers: +$20 text_base, +$24 pixel_base, +$28
// IRQ_LINE, +$2C IRQ_CTRL, +$30 IRQ_STATUS, +$34 LINE, +$38 SCROLL
$FFFFC000 CONSTANT VIDEO-IO
// PALETTE ( -- a ) the palette: 256 colours, a cell each, $AABBGGRR (alpha, blue,
// green, red), write only. At the start a colour's number is $VH: V the brightness, 0 ..
// 11, H the hue (0 grey, 1 red .. 4 yellow .. 7 green .. 9 cyan .. 12 blue .. 14
// magenta); $00 is transparent, $0F black, $71 the pure red, $B0 white. $C0 .. $FF are
// the 8 colours of LCARS in 8 shades each (192 + 8 c + s)
$FFFFC400 CONSTANT PALETTE
// (HUES) ( -- a ) the 16 pure hues of the start palette, a cell each, $00BBGGRR; then
// the 8 colours of LCARS
CREATE (HUES)
    $FFFFFF , $0000FF , $0055FF , $00AAFF ,  $00FFFF , $00FFAA , $00FF55 , $00FF00 ,
    $80FF00 , $FFFF00 , $FFAA00 , $FF5500 ,  $FF0000 , $FF0080 , $FF00FF , $8000FF ,
    $409CFF , $EE99AA , $AA88EE , $BBDD88 ,  $99CCFF , $EE8866 , $4444DD , $66DDFF ,
// (TINT) ( c v -- c' ) a part c (0 .. 255) of a pure hue at the brightness v: up to 7
// darker, from 8 on nearer to white; v < 0: -v eighths of it (LCARS)
: (TINT) ( c v -- c' )
    DUP 0< IF NEGATE * 8 / EXIT THEN
    DUP 8 < IF * 7 / ELSE 7 - OVER 255 SWAP - * 5 * 28 / + THEN ;
// START-COLOUR ( n -- x ) colour n as the palette starts with it, $AABBGGRR (as
// ../display/tools/make_palette.py)
: START-COLOUR ( n -- x )
    255 AND  DUP 16 < IF 17 * 24 LSHIFT EXIT THEN    // black, the alpha 0 .. 255
    DUP 192 < IF
        DUP 4 RSHIFT  SWAP 15 AND                    ( v h )
        ?DUP 0= IF 255 * 11 / $010101 * $FF000000 OR EXIT THEN   // a grey
    ELSE
        DUP 7 AND 1+ NEGATE  SWAP 192 - 3 RSHIFT 16 +            // LCARS
    THEN
    CELLS (HUES) + @  SWAP >R                        ( x  R: v )
    DUP 255 AND R@ (TINT)
    OVER 8 RSHIFT 255 AND R@ (TINT) 8 LSHIFT OR
    SWAP 16 RSHIFT 255 AND R> (TINT) 16 LSHIFT OR
    $FF000000 OR ;
// PAL! ( x n -- ) colour n of the palette is x, $00BBGGRR, solid (its alpha 255)
: PAL! ( x n -- )  CELLS PALETTE +  SWAP $FF000000 OR SWAP ! ;
// ALPHA! ( a n -- ) the alpha of colour n: 0 transparent .. 255 solid; it counts for
// pixels with text behind them (LAYER 2 and 3)
: ALPHA! ( a n -- )  CELLS PALETTE + 3 + C! ;
// PAL-START ( n1 n2 -- ) the colours n1 .. n2 - 1 as at the start (0 256 PAL-START: all)
: PAL-START ( n1 n2 -- )
    SWAP ?DO  I START-COLOUR  I CELLS PALETTE + !  LOOP ;
// SAMPLE-RAM ( -- a ) the sound's sample memory (write only), 512 samples a bank:
// STEREO, bank 0 at +0, bank 1 at +$800, one stereo sample a cell (32-bit stores); mono,
// bank 0 at +0, bank 1 at +$400, two samples to a cell
$FFFF2000 CONSTANT SAMPLE-RAM

// ================================================================ the timers
// Timer 0 interrupts every millisecond (the kernel's handler, vector 19): it counts
// MILLIS and wakes the tasks whose MS has ended. Timer 1 is the program's: T1-START starts it, T1? asks whether its
// period has passed (polled, no interrupt). CYCLES is the board's tick counter.

// CPU-HZ ( -- u ) the processor's ticks a second (the timers' FREQ: 42,000,000)
: CPU-HZ ( -- u )  TIMER-IO 32 + @ ;
// CYCLES ( -- u ) the processor's ticks so far (the board's TICKS; round at 2^32: 102 s)
: CYCLES ( -- u )  BOARD-IO 8 + @ ;
// MS ( n -- ) the task sleeps n milliseconds (timer 0 wakes it); the other tasks run
// meanwhile, and with none awake the processor WAITs. n <= 0: only a PAUSE
: MS ( n -- )
    0 MAX UP@ 44 + !  PAUSE               // U_MS: timer 0 counts it down
    // asleep first, then the look: a wake-up in between is not lost. Woken too early
    // (WAKE, a key's interrupt) it sleeps on
    BEGIN  0 UP@ 128 - !  UP@ 44 + @ WHILE PAUSE REPEAT
    1 UP@ 128 - ! ;                       // STATUS: awake
// T1-START ( us -- ) timer 1: a period of us microseconds (1 .. 50,000,000), from now
// on and again and again; T1? tells when one has passed
: T1-START ( us -- )
    CPU-HZ 1000000 */ 1 MAX  $300 TIMER-IO 16 + !
    TIMER-IO 20 + !  $301 TIMER-IO 16 + ! ;
// T1-STOP ( -- ) timer 1 stopped
: T1-STOP ( -- )  $300 TIMER-IO 16 + ! ;
// T1? ( -- f ) a period of timer 1 has passed since the last T1? (or T1-START)
: T1? ( -- f )
    TIMER-IO 16 + @ $100 AND  DUP IF $301 TIMER-IO 16 + ! THEN  0<> ;
// T1-WAIT ( -- ) wait until a period of timer 1 has passed (a steady loop: T1-START
// once, then T1-WAIT each round); the other tasks run meanwhile
: T1-WAIT ( -- )  BEGIN PAUSE T1? UNTIL ;

// ================================================================ the performance counters
// The processor counts its ticks and what the pipeline does in them (../cpu/perf.v).
// Each tick is one of: STEPS, an instruction goes on; MEMWAIT, stage 4 holds (a load,
// the I/O, the store buffer); LUWAIT, an instruction waits for a load before it; and
// EMPTY, execute has nothing (after a jump, while fetch reads a line). PERF runs a word
// and shows where its ticks went. It counts the whole machine: the interrupts and the
// other tasks too.

// PERF-IO ( -- a ) the performance counters: +0 CTRL (bit 0 RUN; write bit 1 = 1:
// clear), +4 TICKS, +8 STEPS, +12 MEMWAIT, +16 LUWAIT, +20 EMPTY, +24 JUMPS, +28 LOADS,
// +32 STORES, +36 FORWARDS, +40 SBWAIT
$FFFF0C00 CONSTANT PERF-IO
// PERF-START ( -- ) every counter to 0, and counting
: PERF-START ( -- )  3 PERF-IO ! ;
// PERF-STOP ( -- ) stop counting; the counts stay (PERF@, .PERF)
: PERF-STOP ( -- )  0 PERF-IO ! ;
// PERF@ ( n -- u ) counter n: 1 TICKS, 2 STEPS, 3 MEMWAIT, 4 LUWAIT, 5 EMPTY, 6 JUMPS,
// 7 LOADS, 8 STORES, 9 FORWARDS (loads answered by the store buffer or the stack
// cache), 10 SBWAIT (ticks of MEMWAIT spent waiting for the store buffer)
: PERF@ ( n -- u )  CELLS PERF-IO + @ ;
// (PERF.) ( n -- ) counter n, right-aligned in 12 columns
: (PERF.) ( n -- )  PERF@ 12 U.R ;
// (PERF%) ( n -- ) counter n as a share of TICKS: "  12.3 %"
: (PERF%) ( n -- )
    PERF@ 1000 UM*  1 PERF@ 1 MAX  UM/MOD NIP
    10 /MOD 6 U.R  [CHAR] . EMIT  [CHAR] 0 + EMIT  ."  %" ;
// .PERF ( -- ) the counts, the waits as shares of the ticks, and the ticks a step
: .PERF ( -- )
    CR ." TICKS    " 1 (PERF.)
    CR ." STEPS    " 2 (PERF.) 2 (PERF%)
    ."    " 1 PERF@ 100 UM*  2 PERF@ 1 MAX  UM/MOD NIP
    100 /MOD 0 U.R  [CHAR] . EMIT  10 /MOD [CHAR] 0 + EMIT [CHAR] 0 + EMIT
    ."  ticks a step"
    CR ." MEMWAIT  " 3 (PERF.) 3 (PERF%)
    CR ."  SBWAIT  " 10 (PERF.) 10 (PERF%) ."   (of MEMWAIT: the store buffer)"
    CR ." LUWAIT   " 4 (PERF.) 4 (PERF%)
    CR ." EMPTY    " 5 (PERF.) 5 (PERF%)
    CR ." JUMPS    " 6 (PERF.)
    CR ." LOADS    " 7 (PERF.)
    CR ." FORWARDS " 9 (PERF.) ."   (loads that needed no bus)"
    CR ." STORES   " 8 (PERF.) ;
// PERF ( i*x xt -- j*x ) run xt with the counters, then show them (.PERF): e.g.
// ' WORDS PERF, or 1300 ' LOAD PERF
: PERF ( i*x xt -- j*x )  PERF-START EXECUTE PERF-STOP .PERF ;

// ================================================================ the second serial port
// A second serial port, 3.3 V TTL on the header: RX on pin 20 (LED5's), TX on pin 26
// (UART1-IO; a MAX3232 in between for RS-232), 8N1. UART1-OPEN sets its speed and lets
// it receive: the kernel's handler (vector 24, line 8) puts every byte into a queue of
// 1 KB that UART1-KEY reads. UART1-EMIT sends without interrupts. The console (KEY,
// EMIT) stays on the USB-C port.

// (UART1-Q) ( -- a ) the receive queue: 1024 bytes in the system area (S1Q)
$776C00 CONSTANT (UART1-Q)
// (UART1-HEAD) ( -- a ) where the handler puts the next byte (S1VARS + 8)
$776BE8 CONSTANT (UART1-HEAD)
// (UART1-TAIL) ( -- a ) where UART1-KEY takes the next byte (S1VARS + 12)
$776BEC CONSTANT (UART1-TAIL)
// UART1-LOST ( -- a ) Variable: the bytes lost because the receive queue was full (0 at
// COLD and at UART1-OPEN)
$776BF0 CONSTANT UART1-LOST
// UART1-STATUS ( -- x ) its STATUS: bit 0 RXA, 1 TXF, 2 TXE, 3 OVR, 4 FERR, bits 15..8
// the bytes in the receiver's hardware queue, 23..16 in the transmitter's
: UART1-STATUS ( -- x )  UART1-IO 4 + @ ;
// UART1-FLUSH ( -- ) wait until everything is sent (TXE); the other tasks run meanwhile
: UART1-FLUSH ( -- )  BEGIN UART1-STATUS 4 AND 0= WHILE PAUSE REPEAT ;
// UART1-BAUD ( u -- ) its speed: u baud (DIV = CPU-HZ / u, rounded, 16 at least: up to
// 2,625,000 baud); waits until everything is sent first
: UART1-BAUD ( u -- )  UART1-FLUSH  CPU-HZ OVER 2/ +  SWAP /  16 MAX  UART1-IO 8 + ! ;
// UART1-OPEN ( u -- ) at u baud: the receive queue empty, OVR and FERR cleared, UART1-LOST
// 0, receiving (RXIE, interrupt line 8)
: UART1-OPEN ( u -- )
    0 UART1-IO 12 + !  UART1-BAUD
    BEGIN UART1-IO @ $100 AND 0= UNTIL
    $18 UART1-IO 4 + !  (UART1-HEAD) @ (UART1-TAIL) !  0 UART1-LOST !
    8 IRQ-ON  1 UART1-IO 12 + ! ;
// UART1-CLOSE ( -- ) no longer receiving (RXIE off); what is in the queue stays
: UART1-CLOSE ( -- )  0 UART1-IO 12 + ! ;
// UART1-KEY? ( -- f ) a byte waits in the receive queue
: UART1-KEY? ( -- f )  (UART1-HEAD) @ (UART1-TAIL) @ <> ;
// UART1-KEY ( -- c ) the next byte from the receive queue; waits for it, the other
// tasks run meanwhile
: UART1-KEY ( -- c )
    BEGIN UART1-KEY? 0= WHILE PAUSE REPEAT
    (UART1-TAIL) @  DUP (UART1-Q) + C@  SWAP 1+ 1023 AND (UART1-TAIL) ! ;
// UART1-EMIT ( c -- ) send the byte c; while the transmitter's queue (16 bytes) is full
// the other tasks run
: UART1-EMIT ( c -- )  BEGIN UART1-STATUS 2 AND WHILE PAUSE REPEAT  UART1-IO ! ;
// UART1-TYPE ( a u -- ) send the u bytes at a
: UART1-TYPE ( a u -- )  0 ?DO COUNT UART1-EMIT LOOP DROP ;
// UART1-CR ( -- ) send a CR and an LF
: UART1-CR ( -- )  13 UART1-EMIT 10 UART1-EMIT ;
// UART1-TERM ( -- ) a terminal on the second serial port (UART1-OPEN it first): what
// comes is shown (EMIT), the keys typed are sent; Ctrl-X ends it
: UART1-TERM ( -- )
    BEGIN
        UART1-KEY? IF UART1-KEY EMIT THEN
        KEY? IF KEY DUP 24 = IF DROP EXIT THEN UART1-EMIT THEN
        PAUSE
    AGAIN ;

// ================================================================ the interrupt inputs
// Four inputs on LED0 .. LED3's pins (15 .. 18), 3.3 V, pulled up. CTRL holds 4 bits
// for each input k, at bit 4k: EN, its flag interrupts; LEVEL, 0 an edge, 1 a level;
// the polarity POL, for an edge 0 falling, 1 rising, for a level 0 low, 1 high; and
// FILTER, debounced (12.5 ms, for switches). The event sets the flag (a level: the
// flag follows it), with EN 0 too; with EN it interrupts on line 7, 9, 11, 13 (vectors
// 23, 25, 27, 29; the kernel has no handler for them: FORTH asks with EXT?). After
// reset: all 0.

// EXT@ ( -- x ) the inputs now: bits 3..0 (1 high)
: EXT@ ( -- x )  EXT-IO @ 15 AND ;
// EXT? ( k -- f ) input k (0 .. 3) had its event since it was last asked (clears it)
: EXT? ( k -- f )
    1 SWAP 3 AND LSHIFT  DUP EXT-IO 4 + @ AND IF EXT-IO 4 + ! TRUE ELSE DROP FALSE THEN ;
// (EXT-CTRL) ( x mask k -- ) the bits of mask in input k's 4 bits of CTRL to x's
: (EXT-CTRL) ( x mask k -- )
    3 AND 2* 2* >R  R@ LSHIFT  SWAP R> LSHIFT SWAP
    DUP INVERT EXT-IO 8 + @ AND >R  AND R> OR  EXT-IO 8 + ! ;
// EXT-CTRL! ( x k -- ) input k's 4 bits of CTRL: bit 0 EN, 1 LEVEL, 2 POL, 3 FILTER
: EXT-CTRL! ( x k -- )  15 SWAP (EXT-CTRL) ;
// EXT-MODE ( mode k -- ) input k's event (its LEVEL and POL): 0 a falling edge, 1 a
// rising edge, 2 the level low, 3 the level high
: EXT-MODE ( mode k -- )  >R  DUP 1 AND 2* 2* SWAP 2 AND OR  6 R> (EXT-CTRL) ;
// EXT-IRQ ( f k -- ) input k's flag interrupts (f true: EN) or not
: EXT-IRQ ( f k -- )  >R IF 1 ELSE 0 THEN 1 R> (EXT-CTRL) ;
// EXT-FILTER ( f k -- ) input k debounced (f true) or not
: EXT-FILTER ( f k -- )  >R IF 8 ELSE 0 THEN 8 R> (EXT-CTRL) ;

// ================================================================ the buttons
// The board's two buttons (its LEDs are gone: LED0 .. LED3's pins are the interrupt
// inputs, LED4's the real-time clock's SQW, LED5's the second serial port's RX). S1 is the reset
// unless S1-BUTTON makes it a button; S2 held at COLD skips the startup block. A press
// is debounced and remembered until BUTTON? takes it.

// BUTTONS@ ( -- x ) the buttons as they are now: bit 0 S1, bit 1 S2 (1 pressed)
: BUTTONS@ ( -- x )  BOARD-IO 4 + @ 3 AND ;
// BUTTON? ( n -- f ) button n (1 S1, 2 S2) pressed since the last BUTTON? n; S1 only
// after S1-BUTTON
: BUTTON? ( n -- f )
    7 + 1 SWAP LSHIFT  BOARD-IO 12 + @  2DUP AND IF
        7 AND OR BOARD-IO 12 + !  TRUE
    ELSE 2DROP FALSE THEN ;
// S1-BUTTON ( -- ) S1 a button for BUTTON?, no longer the reset (S1-RESET: the reset
// again; until then only a new bitstream or power brings the reset back)
: S1-BUTTON ( -- )  BOARD-IO 12 + @ 6 AND  $101 OR  BOARD-IO 12 + ! ;
// S1-RESET ( -- ) S1 the reset again (held: the whole computer starts again)
: S1-RESET ( -- )  BOARD-IO 12 + @ 4 AND  BOARD-IO 12 + ! ;

// ================================================================ the sound
// The board's amplifier and speaker, and the HDMI cable (SOUND-IO). SOUND-TO picks
// where the sound goes: SPEAKER, HDMI, both (SPEAKER HDMI OR) or none. The sound is
// stereo: SAMPLE2 a left and a right sample (after STEREO), SAMPLE one for both
// channels; the speaker plays left and right mixed. TONE plays a
// square wave made in the hardware, for a time, while the program goes on; NOTE plays
// it and waits. SAMPLE puts one sample into the hardware's queue (64 wait) at
// SAMPLE-RATE. A long sound goes through the two banks of the sample memory, refilled
// by an interrupt from a ring in RAM (SND-START, SND-PUT, SND-WAIT, SND-STOP).

// LOUDNESS ( -- a ) the height of TONE's square wave: 0 .. 32767 (8000 at COLD)
VARIABLE LOUDNESS  8000 LOUDNESS !
// SPEAKER ( -- n ) for SOUND-TO: the board's speaker
1 CONSTANT SPEAKER
// HDMI ( -- n ) for SOUND-TO: the HDMI cable (the TV or the monitor)
2 CONSTANT HDMI
// SOUND-OUT ( -- a ) where the sound goes: SPEAKER, HDMI or both (at COLD HDMI, or
// SPEAKER while S2 is held); SOUND-TO sets it
VARIABLE SOUND-OUT  1 SOUND-OUT !
// SOUND-TO ( n -- ) the sound to SPEAKER, HDMI, both (3) or none (0). HDMI sends the
// picture as HDMI with the sound in it (from the next frame), at 48,000 samples a
// second; without it the picture is DVI, as before. The speaker's amplifier stays on
// if it was and SPEAKER is in n
: SOUND-TO ( n -- )
    3 AND DUP SOUND-OUT !
    SOUND-IO 8 + @ $11 INVERT AND  OVER 2 AND 3 LSHIFT OR
    SWAP 1 AND  SOUND-IO 8 + @ AND  OR  SOUND-IO 8 + ! ;
// SOUND-ON ( -- ) the sound on, where SOUND-OUT says: the amplifier for SPEAKER, the
// sound in the picture for HDMI (TONE, NOTE do it)
: SOUND-ON ( -- )
    SOUND-IO 8 + @ $11 INVERT AND
    SOUND-OUT @ DUP 1 AND  SWAP 2 AND 3 LSHIFT  OR OR  SOUND-IO 8 + ! ;
// SOUND-OFF ( -- ) the tone stopped, the amplifier off (HDMI stays: silent)
: SOUND-OFF ( -- )  0 SOUND-IO 20 + !  SOUND-IO 8 + DUP @ -2 AND SWAP ! ;
// SAMPLE-RATE ( -- u ) the samples a second: 48,000 with HDMI, else CPU-HZ / (128
// DIV), 46,875 (DIV 7)
: SAMPLE-RATE ( -- u )
    SOUND-IO 8 + @ 16 AND IF 48000 EXIT THEN
    CPU-HZ  SOUND-IO 12 + @ 255 AND 128 * / ;
// TONE ( hz ms -- ) a square wave of hz (0: silence) for ms milliseconds, at LOUDNESS;
// it goes on by itself (TONE? tells whether it still sounds)
: TONE ( hz ms -- )
    SOUND-ON  SAMPLE-RATE 1000 */ $FFFFFE MIN >R
    ?DUP IF SAMPLE-RATE SWAP 2* / 1 MAX $FFFF MIN ELSE 0 THEN
    LOUDNESS @ 0 MAX 32767 MIN 16 LSHIFT OR  SOUND-IO 16 + !
    R> SOUND-IO 20 + ! ;
// TONE? ( -- f ) a tone still sounds
: TONE? ( -- f )  SOUND-IO 4 + @ 16 AND 0<> ;
// NOTE ( hz ms -- ) TONE, and wait until it has sounded (a tune: NOTE after NOTE; hz
// 0 a rest)
: NOTE ( hz ms -- )  DUP >R TONE R> MS ;
// BEEP ( -- ) a short beep: 880 Hz, 100 ms (the program goes on)
: BEEP ( -- )  880 100 TONE ;
// STEREO ( -- ) the queue and the sample memory take stereo samples: a cell the left
// sample in bits 15..0, the right one in bits 31..16 (SAMPLE2)
: STEREO ( -- )  SOUND-IO 8 + DUP @ 32 OR SWAP ! ;
// MONO ( -- ) the queue and the sample memory take mono samples, each for left and
// right: as at COLD
: MONO ( -- )  SOUND-IO 8 + DUP @ -33 AND SWAP ! ;
// STEREO? ( -- f ) STEREO is on
: STEREO? ( -- f )  SOUND-IO 8 + @ 32 AND 0<> ;
// SAMPLE ( n -- ) one sample, -32768 .. 32767, into the sound's queue, for left and
// right, in MONO or STEREO; waits while the queue is full (SOUND-ON first)
: SAMPLE ( n -- )  $FFFF AND DUP 16 LSHIFT OR  SOUND-IO ! ;
// SAMPLE2 ( l r -- ) a stereo sample, left and right (-32768 .. 32767 each), into the
// queue; waits while it is full (STEREO and SOUND-ON first)
: SAMPLE2 ( l r -- )  16 LSHIFT SWAP $FFFF AND OR  SOUND-IO ! ;
// GAIN! ( l r -- ) the volume, left and right, 0 .. 65535 each: 32768 is 1.0 (as at
// COLD), 16384 half as loud, 0 silent, 65535 almost twice (loud sounds held at the
// limits). For all of the sound: the queue, the banks and the tone, on the speaker and
// the HDMI cable (the hardware's two multipliers)
: GAIN! ( l r -- )
    0 MAX $FFFF MIN 16 LSHIFT  SWAP 0 MAX $FFFF MIN OR  SOUND-IO 36 + ! ;
// GAIN@ ( -- l r ) the volume, left and right (GAIN!)
: GAIN@ ( -- l r )  SOUND-IO 36 + @ DUP $FFFF AND SWAP 16 RSHIFT ;

// ---- the banks: a long sound from a ring in RAM
// SND-START gives the sound a ring of stereo samples (a cell each: the left sample in
// bits 15..0, the right one in bits 31..16) and starts the sample memory's banks: the
// kernel's handler (line 2, vector 18) fills every bank that has been played with the
// next 512 samples from the ring, silence while it is empty. SND-PUT and SND-PUT2 fill
// the ring and wait (PAUSE) while it is full; SND-WAIT waits until all of it has been
// played, SND-STOP ends it. A ring of 64 KB holds 0.34 s at 48 kHz.

// SND-VARS ( -- a ) the ring's state (SNDVARS): +0 its address, +4 its size - 1,
// +8 its head (SND-PUT), +12 its tail (the handler), +16 the samples of silence
$776630 CONSTANT SND-VARS
// (SND-STEREO) ( -- a ) Variable: STEREO was on before SND-START (SND-STOP restores it)
VARIABLE (SND-STEREO)
// SND-ROOM ( -- n ) the samples the ring still takes
: SND-ROOM ( -- n )
    SND-VARS 12 + @  SND-VARS 8 + @ -  4 -  SND-VARS 4 + @ AND  2 RSHIFT ;
// SND-EMPTY? ( -- f ) the ring is empty: the handler has taken all of it
: SND-EMPTY? ( -- f )  SND-VARS 8 + @  SND-VARS 12 + @ = ;
// SND-UNDER ( -- n ) the samples played as silence since SND-START: the ring was empty
: SND-UNDER ( -- n )  SND-VARS 16 + @ ;
// SND-STOP ( -- ) the banks stopped (PLAY, their interrupt off), MONO again if it was
: SND-STOP ( -- )
    SOUND-IO 8 + DUP @ 12 INVERT AND SWAP !  2 IRQ-OFF  $68 SOUND-IO 24 + !
    (SND-STEREO) @ 0= IF MONO THEN ;
// SND-START ( a u -- ) the ring at a (a cell boundary), u bytes (a power of 2, 4096 at
// least), empty; the banks start, silent until the ring has samples (STEREO, BLEN 512,
// SOUND-ON, their interrupt)
: SND-START ( a u -- )
    SND-STOP  1- SND-VARS 4 + !  SND-VARS !
    0 SND-VARS 8 + !  0 SND-VARS 12 + !  0 SND-VARS 16 + !
    STEREO? (SND-STEREO) !  STEREO  512 SOUND-IO 28 + !
    SAMPLE-RAM $1000 + SAMPLE-RAM DO  0 I !  4 +LOOP
    3 SOUND-IO 32 + !  SOUND-ON  2 IRQ-ON
    SOUND-IO 8 + DUP @ 12 OR SWAP ! ;
// SND-PUT ( x -- ) a stereo sample (left in bits 15..0, right in bits 31..16) into the
// ring; waits while it is full
: SND-PUT ( x -- )
    BEGIN SND-ROOM 0= WHILE PAUSE REPEAT
    SND-VARS 8 + @  DUP SND-VARS @ +  ROT SWAP !
    4 +  SND-VARS 4 + @ AND  SND-VARS 8 + ! ;
// SND-PUT2 ( l r -- ) a left and a right sample (-32768 .. 32767 each) into the ring
: SND-PUT2 ( l r -- )  16 LSHIFT SWAP $FFFF AND OR  SND-PUT ;
// SND-WAIT ( -- ) wait until the ring is empty and its last samples have been played
: SND-WAIT ( -- )
    BEGIN SND-EMPTY? 0= WHILE PAUSE REPEAT  1024000 SAMPLE-RATE / 1+ MS ;

// At COLD: the sound goes to HDMI, or to the speaker while S2 is held (a monitor that
// takes only DVI: hold S2 while the computer starts)
BUTTONS@ 2 AND [IF] SPEAKER [ELSE] HDMI [THEN] SOUND-TO

// ================================================================ the clock
// The frame interrupt counts JIFFIES (one each vertical sync) and the clock: after
// VSYNC-RATE jiffies (60) CLOCK-JIFFY is 0 again and CLOCK, the seconds since midnight,
// + 1 (0 again at 86400). COLD starts it at 00:00:00, or at the time of the
// real-time clock (RTC-LOAD, below), whose SQW then counts the seconds (CLOCK-RTC).

// At midnight (23:59:59 to 00:00:00) the handler adds 1 to DAYS, the days since
// 2020-01-01: the date. DAYS>DATE and DATE>DAYS are the Gregorian calendar (years
// 1 .. 5,000,000, as H. Hinnant's days_from_civil, civil_from_days; his days count
// from 1970-01-01, ours 18262 days later). A time stamp, DAYS * 86400 + CLOCK, fits
// a cell until 2156 (unsigned).

// TIME@ ( -- sec min hour ) the time of day
: TIME@ ( -- sec min hour )  CLOCK @ 60 /MOD 60 /MOD ;
// (TIME!) ( sec min hour -- ) set the clock only (TIME! sets the DS3231 too); the
// second starts now
: (TIME!) ( sec min hour -- )  60 * + 60 * +  86400 MOD  0 CLOCK-JIFFY !  CLOCK ! ;
// .00 ( u -- ) u in two decimal digits (with a leading 0)
: .00 ( u -- )  BASE @ >R DECIMAL  0 <# # # #> TYPE  R> BASE ! ;
// .TIME ( -- ) the time of day: hh:mm:ss
: .TIME ( -- )  TIME@ .00 [CHAR] : EMIT .00 [CHAR] : EMIT .00 ;

// DAYS>DATE ( days -- day month year ) a date of DAYS: the days since 2020-01-01
: DAYS>DATE ( days -- day month year )
    737730 +  146097 /MOD  400 * SWAP                      ( y0 doe )
    DUP DUP 1460 / - OVER 36524 / + OVER 146096 / - 365 /   ( y0 doe yoe )
    ROT OVER + -ROT                                         ( y doe yoe )
    DUP 365 * OVER 4 / + SWAP 100 / - -                     ( y doy )
    DUP 5 * 2 + 153 /                                       ( y doy mp )
    DUP 153 * 2 + 5 / ROT SWAP - 1+                         ( y mp day )
    SWAP DUP 10 < IF 3 + ELSE 9 - THEN                      ( y day month )
    ROT OVER 3 < IF 1+ THEN ;
// DATE>DAYS ( day month year -- days ) the days since 2020-01-01 of a date
: DATE>DAYS ( day month year -- days )
    OVER 3 < IF 1- THEN  400 /MOD 146097 * >R              ( day month yoe )
    SWAP DUP 2 > IF 3 - ELSE 9 + THEN 153 * 2 + 5 /         ( day yoe doy0 )
    ROT + 1-                                                ( yoe doy )
    SWAP DUP 365 * OVER 4 / + SWAP 100 / - +                ( doe )
    R> + 737730 - ;
// DATE@ ( -- day month year ) the date
: DATE@ ( -- day month year )  DAYS @ DAYS>DATE ;
// (DATE!) ( day month year -- ) set the date only (DATE! sets the DS3231 too); the
// time stays
: (DATE!) ( day month year -- )  DATE>DAYS DAYS ! ;
// .0R ( u w -- ) u in w decimal digits, with leading 0s
: .0R ( u w -- )  BASE @ >R DECIMAL  >R 0 <# R> 0 ?DO # LOOP #> TYPE  R> BASE ! ;
// (.DATE) ( day month year -- ) a date: yyyy-mm-dd
: (.DATE) ( day month year -- )  4 .0R [CHAR] - EMIT 2 .0R [CHAR] - EMIT 2 .0R ;
// .DATE ( -- ) the date: yyyy-mm-dd
: .DATE ( -- )  DATE@ (.DATE) ;
// .STAMP ( secs -- ) a time stamp (the seconds since 2020-01-01): yyyy-mm-dd hh:mm:ss
// (19 characters)
: .STAMP ( secs -- )
    0 86400 UM/MOD DAYS>DATE (.DATE) SPACE
    60 /MOD 60 /MOD 2 .0R [CHAR] : EMIT 2 .0R [CHAR] : EMIT 2 .0R ;
// TIME&DATE ( -- sec min hour day month year ) the time and the date of one moment:
// read again when midnight came between
: TIME&DATE ( -- sec min hour day month year )
    BEGIN DAYS @ CLOCK @ OVER DAYS @ <> WHILE 2DROP REPEAT  ( days secs )
    SWAP >R 60 /MOD 60 /MOD R> DAYS>DATE ;
// NOW ( -- secs ) the seconds since 2020-01-01, a time stamp (.STAMP shows it): read
// again when midnight came between
: NOW ( -- secs )
    BEGIN DAYS @ CLOCK @ OVER DAYS @ <> WHILE 2DROP REPEAT
    SWAP 86400 * + ;

// ================================================================ the real-time clock
// A DS3231 module (with an AT24C32 EEPROM) on the board's pins 48 SDA, 49 SCL and
// 19 SQW (LED4's pin): the I2C bus of ../rtc/i2c.v, at I2C-IO. The I2C words do a byte each: a
// START and a device's address with I2C-START, then I2C-PUT, I2C-GET, I2C-LAST,
// I2C-STOP; I2C-READ and I2C-WRITE move bytes from and to a device's registers.
//
// The DS3231 keeps the time on its battery, in BCD. COLD does RTC-LOAD: the clock
// (CLOCK, DAYS) from the DS3231, at the start of the DS3231's next second, and
// CLOCK-RTC: from then on the real-time clock's interrupt (line 15, vector 31) counts
// a second at each tick of the DS3231's SQW, not each 60 frames (the board's crystal
// is off by up to 50 ppm, the DS3231 by 2). TIME! and DATE! set both. Without the
// module RTC-LOAD finds nothing, says nothing, and the clock starts at 00:00:00
// 2020-01-01.
//
// The module's EEPROM: 4096 bytes that stay (EEC@ EEC! EE-READ EE-WRITE); a write
// takes up to 10 ms.

// I2C-IO ( -- a ) the real-time clock's I2C bus: +0 CMD, +4 STATUS (bit 0 SECF, 1 SQW,
// 2 BUSY, 3 NAK, 15..8 the byte read), +8 DIV, +12 SECS, +16 CTRL (bit 0 SECIE: SECF
// interrupts, line 15)
$FFFF0900 CONSTANT I2C-IO
// RTC-ADDR ( -- dev ) the DS3231's I2C address
$68 CONSTANT RTC-ADDR
// EE-ADDR ( -- dev ) the I2C address of the module's AT24C32 EEPROM (A0 .. A2 open)
$57 CONSTANT EE-ADDR

// (I2C) ( cmd -- status ) a command to the I2C bus (CMD); waits until it is done
: (I2C) ( cmd -- status )  I2C-IO !  BEGIN I2C-IO 4 + @ DUP 4 AND WHILE DROP REPEAT ;
// I2C-START ( dev rw -- f ) a START (a repeated one when the bus is ours), then the
// address of device dev (0 .. 127) to write (rw 0) or to read (rw 1); true: it answered
: I2C-START ( dev rw -- f )  1 AND SWAP 2* OR 255 AND $300 OR (I2C) 8 AND 0= ;
// I2C-PUT ( b -- f ) a byte to the device; true: it answered (ACK)
: I2C-PUT ( b -- f )  255 AND $200 OR (I2C) 8 AND 0= ;
// I2C-GET ( -- b ) a byte from the device, and another one wanted (ACK)
: I2C-GET ( -- b )  $600 (I2C) 8 RSHIFT 255 AND ;
// I2C-LAST ( -- b ) the last byte from the device (NACK), then a STOP
: I2C-LAST ( -- b )  $1E00 (I2C) 8 RSHIFT 255 AND ;
// I2C-STOP ( -- ) a STOP: the bus is free
: I2C-STOP ( -- )  $1000 (I2C) DROP ;
// I2C-RESET ( -- ) nine clocks and a STOP: frees the bus from a device that was cut off
// in the middle of sending
: I2C-RESET ( -- )  $1E00 (I2C) DROP ;
// I2C? ( dev -- f ) device dev answers on the bus
: I2C? ( dev -- f )  0 I2C-START I2C-STOP ;
// I2C-READ ( a n reg dev -- f ) n bytes (1 or more) of device dev's registers, from reg
// on, into a; false: the device did not answer (a is not changed)
: I2C-READ ( a n reg dev -- f )
    DUP >R 0 I2C-START 0= IF R> DROP 2DROP DROP I2C-STOP FALSE EXIT THEN
    I2C-PUT DROP  R> 1 I2C-START 0= IF 2DROP I2C-STOP FALSE EXIT THEN
    1- 0 ?DO I2C-GET OVER C! 1+ LOOP  I2C-LAST SWAP C!  TRUE ;
// I2C-WRITE ( a n reg dev -- f ) the n bytes at a into device dev's registers, from reg
// on; false: the device did not answer
: I2C-WRITE ( a n reg dev -- f )
    0 I2C-START 0= IF 2DROP DROP I2C-STOP FALSE EXIT THEN
    I2C-PUT DROP  0 ?DO DUP C@ I2C-PUT DROP 1+ LOOP DROP  I2C-STOP TRUE ;

// RTC-BUF ( -- a ) 8 bytes: the DS3231's registers, as RTC@ and RTC! move them
CREATE RTC-BUF 8 ALLOT
// RTC-FOUND ( -- a ) Variable: true when RTC-LOAD found the DS3231 (TIME! and DATE! then
// set it too)
VARIABLE RTC-FOUND
// RTC-C@ ( i -- x ) byte i of RTC-BUF
: RTC-C@ ( i -- x )  RTC-BUF + C@ ;
// RTC-C! ( x i -- ) byte i of RTC-BUF
: RTC-C! ( x i -- )  RTC-BUF + C! ;
// BCD> ( x -- u ) a BCD byte as a number (0 .. 99)
: BCD> ( x -- u )  DUP 4 RSHIFT 10 * SWAP 15 AND + ;
// >BCD ( u -- x ) a number 0 .. 99 as a BCD byte
: >BCD ( u -- x )  10 /MOD 4 LSHIFT OR ;
// (HOUR>) ( x -- hour ) the DS3231's hours register as 0 .. 23 (24-hour mode, or
// 12-hour with AM / PM)
: (HOUR>) ( x -- hour )
    DUP $40 AND IF
        DUP $1F AND BCD> 12 MOD  SWAP $20 AND IF 12 + THEN
    ELSE $3F AND BCD> THEN ;
// RTC@ ( -- sec min hour day month year true | false ) the DS3231's time and date;
// false: it did not answer
: RTC@ ( -- sec min hour day month year true | false )
    RTC-BUF 7 0 RTC-ADDR I2C-READ 0= IF FALSE EXIT THEN
    0 RTC-C@ $7F AND BCD>  1 RTC-C@ $7F AND BCD>  2 RTC-C@ (HOUR>)
    4 RTC-C@ $3F AND BCD>  5 RTC-C@ $1F AND BCD>
    6 RTC-C@ BCD> 2000 +  5 RTC-C@ $80 AND IF 100 + THEN  TRUE ;
// (RTC-BUF!) ( sec min hour day month year -- ) a time and a date into RTC-BUF, as the
// DS3231's registers 0 .. 6 (24-hour mode; the day of the week 1 Monday .. 7 Sunday;
// the years 2000 .. 2199)
: (RTC-BUF!) ( sec min hour day month year -- )
    2 PICK 2 PICK 2 PICK DATE>DAYS 3 + 7 MOD 1+ 3 RTC-C!
    2000 - 0 MAX 199 MIN  100 /MOD SWAP >BCD 6 RTC-C!
    SWAP >BCD SWAP IF $80 OR THEN 5 RTC-C!
    >BCD 4 RTC-C!  >BCD 2 RTC-C!  >BCD 1 RTC-C!  >BCD 0 RTC-C! ;
// RTC! ( sec min hour day month year -- f ) set the DS3231 (not the clock: TIME! and
// DATE! set both), and clear its OSF; its second starts now: SQW ticks a second later;
// false: it did not answer
: RTC! ( sec min hour day month year -- f )
    (RTC-BUF!)  RTC-BUF 7 0 RTC-ADDR I2C-WRITE
    0 0 RTC-C!  RTC-BUF 1 $0F RTC-ADDR I2C-WRITE AND ;
// RTC-LOST? ( -- f ) the DS3231's oscillator stopped since its time was set (OSF: no
// battery, or a new one), so its time is wrong
: RTC-LOST? ( -- f )  RTC-BUF 1 $0F RTC-ADDR I2C-READ  0 RTC-C@ $80 AND 0<> AND ;
// RTC-SQW ( -- ) the DS3231's SQW a 1 Hz square wave (CONTROL 0: the oscillator runs on
// the battery too, no alarm interrupts)
: RTC-SQW ( -- )  0 0 RTC-C!  RTC-BUF 1 $0E RTC-ADDR I2C-WRITE DROP ;
// RTC-TEMP ( -- n ) the DS3231's temperature in quarters of a degree Celsius (it measures
// it every 64 s, to correct its crystal)
: RTC-TEMP ( -- n )
    RTC-BUF 2 $11 RTC-ADDR I2C-READ DROP
    0 RTC-C@ DUP $80 AND IF 256 - THEN 4 *  1 RTC-C@ 6 RSHIFT + ;
// .RTC ( -- ) the DS3231's date, time and temperature: yyyy-mm-dd hh:mm:ss tt C
: .RTC ( -- )
    RTC@ 0= IF ." no RTC" EXIT THEN
    (.DATE) SPACE .00 [CHAR] : EMIT .00 [CHAR] : EMIT .00
    SPACE RTC-TEMP 4 / . ." C" ;
// (SQW-WAIT) ( -- f ) wait for the DS3231's next second (SQW falls), 1.25 s at most;
// false: no tick came (SQW not wired, or not a square wave)
: (SQW-WAIT) ( -- f )
    1 I2C-IO 4 + !  CYCLES
    BEGIN
        I2C-IO 4 + @ 1 AND IF DROP 1 I2C-IO 4 + ! TRUE EXIT THEN
        CYCLES OVER -  CPU-HZ 5 4 */  U>
    UNTIL DROP FALSE ;
// RTC-LOAD ( -- ) the clock (CLOCK, DAYS) from the DS3231, at the start of its next
// second, and CLOCK-RTC set when its SQW ticks (then its interrupt counts the seconds:
// SECIE on); prints the time it took (nothing without a DS3231). COLD does it.
: RTC-LOAD ( -- )
    0 I2C-IO 16 + !  0 CLOCK-RTC !  FALSE RTC-FOUND !
    I2C-RESET
    RTC-ADDR I2C? 0= IF EXIT THEN
    TRUE RTC-FOUND !
    RTC-LOST? >R  RTC-SQW  (SQW-WAIT) >R
    RTC@ 0= IF R> R> 2DROP ." RTC: no answer" CR EXIT THEN
    (DATE!) (TIME!)
    R> IF I2C-IO CLOCK-RTC !  1 I2C-IO 16 + ! THEN
    ." RTC " .DATE SPACE .TIME
    CLOCK-RTC @ 0= IF ."  (no SQW on pin 19: the seconds from the frames)" THEN CR
    R> IF ." RTC: its time was lost (battery?): set it with TIME! and DATE!" CR THEN ;
// TIME! ( sec min hour -- ) set the clock, and the DS3231 when there is one; the second
// starts now
: TIME! ( sec min hour -- )
    (TIME!)  RTC-FOUND @ IF  TIME&DATE RTC! DROP  1 I2C-IO 4 + !  THEN ;
// DATE! ( day month year -- ) set the date, and the DS3231's when there is one; the time
// stays
: DATE! ( day month year -- )
    (DATE!)  RTC-FOUND @ IF
        TIME&DATE (RTC-BUF!)  RTC-BUF 3 + 4 3 RTC-ADDR I2C-WRITE DROP
    THEN ;

// (EE-AT) ( ee -- ) the EEPROM's address ee (0 .. 4095) to go on from (a START, the
// device, 2 bytes); ABORT when there is no EEPROM
: (EE-AT) ( ee -- )
    EE-ADDR 0 I2C-START 0= IF I2C-STOP TRUE ABORT" no EEPROM" THEN
    DUP 8 RSHIFT 15 AND I2C-PUT DROP  255 AND I2C-PUT DROP ;
// (EE-WAIT) ( -- ) wait while the EEPROM writes (it does not answer then), 20 ms at most
: (EE-WAIT) ( -- )
    CYCLES BEGIN  EE-ADDR I2C? IF DROP EXIT THEN  CYCLES OVER - CPU-HZ 50 / U>  UNTIL
    DROP ;
// EEC@ ( ee -- c ) byte ee (0 .. 4095) of the EEPROM
: EEC@ ( ee -- c )  (EE-AT)  EE-ADDR 1 I2C-START DROP  I2C-LAST ;
// EEC! ( c ee -- ) byte ee (0 .. 4095) of the EEPROM; waits until it is written
: EEC! ( c ee -- )  (EE-AT)  I2C-PUT DROP I2C-STOP  (EE-WAIT) ;
// EE-READ ( a n ee -- ) n bytes (1 or more) of the EEPROM, from ee on, into a
: EE-READ ( a n ee -- )
    (EE-AT)  EE-ADDR 1 I2C-START DROP
    1- 0 ?DO I2C-GET OVER C! 1+ LOOP  I2C-LAST SWAP C! ;
// EE-WRITE ( a n ee -- ) the n bytes at a into the EEPROM, from ee on: a page (32
// bytes) at a time, each waited for
: EE-WRITE ( a n ee -- )
    BEGIN OVER 0> WHILE
        DUP 31 AND 32 SWAP -  2 PICK MIN >R          ( a n ee  R: k, to the page's end )
        DUP (EE-AT)  2 PICK R@ 0 ?DO DUP C@ I2C-PUT DROP 1+ LOOP DROP
        I2C-STOP (EE-WAIT)
        R@ +  ROT R@ +  ROT R> -  ROT
    REPEAT DROP 2DROP ;

// ================================================================ rectangles
// The pixels: x 0 .. 639, y 0 .. 479, a byte each at PIXEL-RAM + 640 y + x (the screen
// is write-through: what is stored there shows). What lies outside is left out.

// P-RECT ( x y w h colour -- ) a rectangle's outline: x y its top left corner, w h
// its size (nothing when w or h is below 1)
: P-RECT ( x y w h colour -- )
    >R
    OVER 1 < OVER 1 < OR IF 2DROP 2DROP R> DROP EXIT THEN
    2OVER ROT + 1- -ROT + 1- SWAP           ( x y x1 y1 )
    3 PICK 2 PICK 4 PICK R@ P-HLINE         // the top
    3 PICK 2 PICK 2 PICK R@ P-HLINE         // the bottom
    3 PICK 3 PICK 2 PICK R@ P-VLINE         // the left
    OVER 3 PICK 2 PICK R@ P-VLINE           // the right
    2DROP 2DROP R> DROP ;

// ================================================================ the blitter
// The blitter (../display/blitter.v) fills and copies rectangles of bytes in the
// screen's region, $780000 .. $7FFFFF, by itself (a computer built without it: the
// processor does the same, at once, slower): FILL about 75 MB/s, COPY about
// 27 MB/s, from and to any bytes. A rectangle: a w bytes wide (1 .. 1023), h rows high
// (1 .. 1023), its rows stride bytes apart (640 for the pixels, 320 for the text:
// 4 bytes a cell; a picture in SPARE-RAM: its width). BFILL BLIT BLIT-KEY start it
// and go on at once (they first wait until it has finished the one before):
// BLIT-WAIT before the processor writes the bytes it works on. The processor may
// read anything, and write the rest of the screen, while it works.

// BLIT-IO ( -- a ) the blitter: +0 SRC, +4 DST, +8 SIZE (w bits 9..0, h bits 25..16),
// +12 STRIDE (source 15..0, destination 31..16), +16 COLOUR, +20 CMD (0 FILL, 1 COPY,
// 2 COPY-KEY; +4 IE), +24 ACK; a read: STATUS (bit 0 BUSY, 1 DONE, 2 IE, 3 there)
$FFFF0D00 CONSTANT BLIT-IO
// SPARE-RAM ( -- a ) the screen region's free memory, $7DB000 .. $7FFBEF (150,512
// bytes), right after the pixels: for tiles and pictures off the screen, which BLIT
// and BLIT-KEY copy onto it. $7FFBF0 .. $7FFFFF is BLIT's own row (BLIT-ROW)
$7DB000 CONSTANT SPARE-RAM
// BLIT? ( -- f ) the blitter is there (the computer may be built without it: BLIT=0)
: BLIT? ( -- f )  BLIT-IO @ 8 AND 0<> ;
// BLIT-WAIT ( -- ) wait until the blitter has finished (PAUSE meanwhile)
: BLIT-WAIT ( -- )  BEGIN BLIT-IO @ 1 AND WHILE PAUSE REPEAT ;
// B-W ( -- a ) the processor's blitter, without one: a row's width
VARIABLE B-W
// B-SS ( -- a ) its source stride
VARIABLE B-SS
// B-DS ( -- a ) its destination stride
VARIABLE B-DS
// B-OP ( -- a ) its operation
VARIABLE B-OP
// B-X ( -- a ) the pattern of FILL (BFILL keeps it here too)
VARIABLE B-X
// (SOFT-ROW) ( src dst -- ) one row of B-W bytes, as the blitter does it
: (SOFT-ROW) ( src dst -- )
    B-OP @ 0= IF                             // FILL: the byte of the word
        NIP B-W @ 0 ?DO  B-X @ OVER I + 3 AND 8 * RSHIFT  OVER I + C!  LOOP
        DROP EXIT
    THEN
    B-OP @ 1 = IF B-W @ MOVE EXIT THEN       // COPY
    B-W @ 0 ?DO OVER I + C@ ?DUP IF OVER I + C! THEN LOOP 2DROP ;  // KEY
// (SOFT) ( src dst w h sstride dstride op -- ) the blitter's work done by the
// processor, a row at a time from the first (a computer built without it)
: (SOFT) ( src dst w h sstride dstride op -- )
    B-OP ! B-DS ! B-SS ! SWAP B-W !
    0 ?DO  2DUP (SOFT-ROW)  B-DS @ + SWAP B-SS @ + SWAP  LOOP 2DROP ;
// (BLIT) ( src dst w h sstride dstride op -- ) wait for the blitter, then start
// operation op (0 FILL, 1 COPY, 2 COPY-KEY) with these registers; without a
// blitter the processor does it at once ((SOFT))
: (BLIT) ( src dst w h sstride dstride op -- )
    BLIT? 0= IF (SOFT) EXIT THEN
    >R BLIT-WAIT
    16 LSHIFT SWAP $FFFF AND OR  BLIT-IO 12 + !
    $3FF AND 16 LSHIFT SWAP $3FF AND OR  BLIT-IO 8 + !
    BLIT-IO 4 + !  BLIT-IO !  R> BLIT-IO 20 + ! ;
// BFILL ( a w h stride x -- ) start filling the rectangle at a with the 32-bit pattern
// x: byte k of every aligned word gets byte k of x (a colour c of the pixels: c
// $01010101 *; a text cell: the cell)
: BFILL ( a w h stride x -- )
    BLIT-WAIT  DUP B-X !  BLIT-IO 16 + !  >R 2>R 0 SWAP 2R> 0 R> 0 (BLIT) ;
// BLIT-ROW ( -- a ) where BLIT puts a row that overlaps itself: the region's last
// 1,040 bytes
$7FFBF0 CONSTANT BLIT-ROW
// (BLIT-ROW) ( src dst w -- ) copy one row; when its destination lies inside its source
// (dst - src below w), through BLIT-ROW
: (BLIT-ROW) ( src dst w -- )
    2DUP SWAP 4 PICK - U> IF                 // 0 <= dst - src < w
        >R  SWAP BLIT-ROW R@ 1 0 0 1 (BLIT)  // the row there ...
        BLIT-ROW SWAP R> 1 0 0 1 (BLIT)      // ... and back where it goes
    ELSE 1 0 0 1 (BLIT) THEN ;
// (BLIT-UP) ( src dst w h sstride dstride -- ) copy a row at a time, the last row first
// (h at least 1; each row through (BLIT-ROW))
: (BLIT-UP) ( src dst w h sstride dstride -- )
    2SWAP >R >R 2SWAP R> -ROT                ( ss ds w src dst  R: h )
    0 R> 1- DO                               // I = h - 1 .. 0
        OVER I 6 PICK * +  OVER I 6 PICK * +  4 PICK (BLIT-ROW)
    -1 +LOOP
    2DROP 2DROP DROP ;
// BLIT ( src dst w h sstride dstride -- ) start copying the rectangle at src to dst.
// When dst lies above src and inside the source's bytes (scrolling down or right),
// it copies a row at a time from the last row (rows overlapping themselves through
// BLIT-ROW), and waits; give both the same stride then
: BLIT ( src dst w h sstride dstride -- )
    5 PICK 5 PICK U<  >R                     // src < dst
    4 PICK 6 PICK 4 PICK 1- 4 PICK * + 5 PICK + U<  R> AND   // dst < the source's end
    3 PICK 0> AND IF
        (BLIT-UP) BLIT-WAIT
    ELSE 1 (BLIT) THEN ;
// BLIT-KEY ( src dst w h sstride dstride -- ) start copying the rectangle at src to
// dst, but not the bytes 0 of src: they are transparent (as a sprite's pixel 0).
// src and dst must not overlap
: BLIT-KEY ( src dst w h sstride dstride -- )  2 (BLIT) ;

// G-RECT ( x y w h colour -- ) a filled rectangle: x y its top left corner, w h its
// size; the blitter fills it (BFILL, waited for), else FILL a row at a time
: G-RECT ( x y w h colour -- )
    >R  SWAP 2SWAP >R                ( h w x  R: colour y )
    TUCK + 640 MIN SWAP 0 MAX               ( h x1 x0 )
    TUCK -                                  ( h x0 n )
    ROT R>  TUCK + 480 MIN SWAP 0 MAX       ( x0 n y1 y0 )
    TUCK -                                  ( x0 n y0 h )
    2 PICK 0> OVER 0> AND 0= IF 2DROP 2DROP R> DROP EXIT THEN
    >R  640 * ROT + PIXEL-RAM +             ( n a  R: colour h )
    SWAP R>  R> $FF AND                     ( a n h c )
    BLIT? IF
        >R 640 R> $01010101 * BFILL BLIT-WAIT
    ELSE
        -ROT 0 ?DO  2 PICK I 640 * +  OVER 3 PICK FILL  LOOP  DROP 2DROP
    THEN ;

// ================================================================ sprites
// 32 sprites of 16 x 16 pixels over the text and the graphics (../display/sprites.v).
// A pixel is a colour number of the palette (1 .. 255); 0 is transparent. Sprite 0 is
// in front of sprite 1, and so on to 31; all of them are in front of the text and the
// graphics. A sprite shows one of 32 patterns, maybe flipped (S-HFLIP S-VFLIP) and
// twice as wide or high (S-X2 S-Y2), its top left corner at x y in pixels (-1024 ..
// 1023: partly or wholly off the screen is fine). The text window and its scrolling
// move no sprite. A program with more images than patterns keeps them in its memory
// (256 bytes each) and copies the ones it shows with PATTERN! when they change.
//
// The words write the sprite table; the hardware takes the whole table in the
// vertical blank (line 522), so a frame shows one table: FRAME-WAIT, then move the
// sprites, and they move together. SPRITES-HOLD keeps the old table on the screen
// while many sprites change, SPRITES-SHOW lets all the changes through at once.
// Sprite 0 is the mouse's pointer after MOUSE-ON.

// SPRITE-RAM ( -- a ) the sprite table: sprite n's POS at SPRITE-RAM + 8 n (x bits
// 10..0, y bits 26..16, both signed), its LOOK at + 4 (bits 4..0 the pattern, S-ON ..)
$FFFFC800 CONSTANT SPRITE-RAM
// SPRITE-IO ( -- a ) the sprites' registers: +0 SPR_CTRL (bit 0 HOLD, 1 SSIE, 2 SBIE),
// +4 SPR_STATUS (bit 0 SS, 1 SB, 2 OVER), +8 SS_COLL, +12 SB_COLL
$FFFFC040 CONSTANT SPRITE-IO
// PATTERN-RAM ( -- a ) the sprites' 32 patterns of 16 x 16 bytes (write only): pattern
// p, row r, column c at PATTERN-RAM + 256 p + 16 r + c
$FFFF4000 CONSTANT PATTERN-RAM
// S-ON ( -- x ) a bit of a sprite's LOOK: the sprite is shown
$10000 CONSTANT S-ON
// S-HFLIP ( -- x ) a bit of a sprite's LOOK: left and right swapped
$20000 CONSTANT S-HFLIP
// S-VFLIP ( -- x ) a bit of a sprite's LOOK: top and bottom swapped
$40000 CONSTANT S-VFLIP
// S-X2 ( -- x ) a bit of a sprite's LOOK: twice as wide (each pixel 2 wide: 32 pixels)
$80000 CONSTANT S-X2
// S-Y2 ( -- x ) a bit of a sprite's LOOK: twice as high (each pixel 2 high: 32 lines)
$100000 CONSTANT S-Y2

// PATTERN ( p -- a ) where pattern p (0 .. 31) is in PATTERN-RAM: 16 rows of 16 bytes
: PATTERN ( p -- a )  31 AND 256 * PATTERN-RAM + ;
// PATTERN! ( a p -- ) 256 bytes at a (16 rows of 16 colour numbers) into pattern p
: PATTERN! ( a p -- )  PATTERN 256 MOVE ;
// PATTERN-FILL ( colour p -- ) every pixel of pattern p the colour (0: all transparent)
: PATTERN-FILL ( colour p -- )  PATTERN 256 ROT FILL ;
// PATTERN-PIXEL! ( colour c r p -- ) the pixel at column c, row r (0 .. 15) of pattern
// p
: PATTERN-PIXEL! ( colour c r p -- )  PATTERN SWAP 15 AND 16 * + SWAP 15 AND + C! ;
// GRAB ( x y p -- ) the 16 x 16 pixels of the graphics (PIXEL-RAM) at x y (0 .. 624,
// 0 .. 464) into pattern p: draw a sprite with P! P-LINE G-RECT .., then GRAB it
: GRAB ( x y p -- )
    PATTERN >R  640 * + PIXEL-RAM +  R>     ( src dst )
    16 0 DO  2DUP 16 MOVE  SWAP 640 + SWAP 16 +  LOOP  2DROP ;

// SPRITE-POS ( n -- a ) where sprite n's POS is in SPRITE-RAM (its LOOK at a + 4)
: SPRITE-POS ( n -- a )  31 AND 8 * SPRITE-RAM + ;
// SPRITE-XY! ( x y n -- ) put sprite n's top left corner at x y (pixels, -1024 .. 1023)
: SPRITE-XY! ( x y n -- )  >R  $7FF AND 16 LSHIFT  SWAP $7FF AND OR  R> SPRITE-POS ! ;
// (S11) ( u -- n ) the low 11 bits of u, signed
: (S11) ( u -- n )  $7FF AND  DUP $400 AND IF $800 - THEN ;
// SPRITE-XY@ ( n -- x y ) where sprite n's top left corner is
: SPRITE-XY@ ( n -- x y )  SPRITE-POS @  DUP (S11)  SWAP 16 RSHIFT (S11) ;
// SPRITE-LOOK! ( look n -- ) sprite n's LOOK: the pattern (0 .. 31) ORed with S-ON
// S-HFLIP S-VFLIP S-X2 S-Y2
: SPRITE-LOOK! ( look n -- )  SPRITE-POS CELL+ ! ;
// SPRITE-LOOK@ ( n -- look ) sprite n's LOOK
: SPRITE-LOOK@ ( n -- look )  SPRITE-POS CELL+ @ ;
// SPRITE ( x y p n -- ) sprite n shows pattern p at x y: on, not flipped, not enlarged
: SPRITE ( x y p n -- )  >R  31 AND S-ON OR  R@ SPRITE-LOOK!  R> SPRITE-XY! ;
// SPRITE-PATTERN ( p n -- ) sprite n shows pattern p (the rest of its LOOK stays)
: SPRITE-PATTERN ( p n -- )
    DUP >R SPRITE-LOOK@ -32 AND  SWAP 31 AND OR  R> SPRITE-LOOK! ;
// SPRITE-SET ( x n -- ) the bits x of sprite n's LOOK set (S-ON S-HFLIP S-VFLIP S-X2
// S-Y2, ORed)
: SPRITE-SET ( x n -- )  DUP >R SPRITE-LOOK@ OR R> SPRITE-LOOK! ;
// SPRITE-CLEAR ( x n -- ) the bits x of sprite n's LOOK cleared
: SPRITE-CLEAR ( x n -- )  DUP >R SPRITE-LOOK@ SWAP INVERT AND R> SPRITE-LOOK! ;
// SPRITE-ON ( n -- ) show sprite n
: SPRITE-ON ( n -- )  S-ON SWAP SPRITE-SET ;
// SPRITE-OFF ( n -- ) hide sprite n
: SPRITE-OFF ( n -- )  S-ON SWAP SPRITE-CLEAR ;
// SPRITES-OFF ( -- ) hide all 32 sprites (the mouse's pointer too)
: SPRITES-OFF ( -- )  32 0 DO I SPRITE-OFF LOOP ;
// SPRITES-HOLD ( -- ) the screen keeps the sprites as they are until SPRITES-SHOW
: SPRITES-HOLD ( -- )  SPRITE-IO @ 1 OR SPRITE-IO ! ;
// SPRITES-SHOW ( -- ) the sprite table shows again, all changes since SPRITES-HOLD at
// once, from the next frame
: SPRITES-SHOW ( -- )  SPRITE-IO @ -2 AND SPRITE-IO ! ;
// FRAME-WAIT ( -- ) wait for the next frame interrupt (FRAMES + 1: the vertical blank
// starts); the other tasks run meanwhile
: FRAME-WAIT ( -- )  FRAMES @ BEGIN PAUSE FRAMES @ OVER <> UNTIL DROP ;
// COLLISIONS ( -- ss sb ) the sprites that touched another sprite (ss: bit n sprite n)
// and the background (sb: a graphics pixel not 0, or a character's ink) since the last
// COLLISIONS; a frame's findings come in once, after it is drawn
: COLLISIONS ( -- ss sb )
    SPRITE-IO 8 + @ DUP SPRITE-IO 8 + !  SPRITE-IO 12 + @ DUP SPRITE-IO 12 + ! ;
// SPRITES-OVER? ( -- f ) since the last SPRITES-OVER? a line had more sprites than the
// hardware had time for (more than 22 wide ones, S-X2): some were left out on it
: SPRITES-OVER? ( -- f )  SPRITE-IO 4 + @ 4 AND  DUP SPRITE-IO 4 + !  0<> ;

// ================================================================ the mouse
// The USB mouse at the CH9350 module (KBD-IO). After MOUSE-ON the frame interrupt
// follows it 60 times a second: MOUSE-X and MOUSE-Y (kept on the screen, 0 .. 639 and
// 0 .. 479), the buttons, the wheel and the clicks of each button; sprite 0 is the
// pointer, an arrow (pattern 31), its hot spot at MOUSE-X MOUSE-Y. The kernel's
// handler keeps its cells in the drivers' state (DRIVERS + 12 .., memmap.inc).

// MOUSE-FLAGS ( -- a ) Variable: bit 0 the mouse is followed, bit 1 sprite 0 is the
// pointer; MOUSE-ON, MOUSE-SHOW, MOUSE-HIDE and MOUSE-OFF set it
$770C0C CONSTANT MOUSE-FLAGS
// MOUSE-X ( -- a ) Variable: the pointer's x, 0 .. 639 (the frame interrupt moves it;
// a store puts the pointer there)
$770C10 CONSTANT MOUSE-X
// MOUSE-Y ( -- a ) Variable: the pointer's y, 0 .. 479
$770C14 CONSTANT MOUSE-Y
// MOUSE-BUTTONS ( -- a ) Variable: the buttons held now: bit 0 left, 1 right, 2 middle
$770C18 CONSTANT MOUSE-BUTTONS
// MOUSE-WHEEL ( -- a ) Variable: the wheel's clicks, summed (one way +, the other -)
$770C1C CONSTANT MOUSE-WHEEL
// MOUSE-HOT ( -- a ) two cells: the pixel of the pointer's pattern that is at MOUSE-X
// MOUSE-Y (column, row)
$770C20 CONSTANT MOUSE-HOT
// MOUSE-CLICKS ( -- a ) three cells: the presses of the left, right and middle button,
// counted by the frame interrupt
$770C60 CONSTANT MOUSE-CLICKS
// MOUSE-SEEN ( -- a ) three cells: MOUSE-CLICKS as MOUSE-CLICK? saw them last
CREATE MOUSE-SEEN  0 , 0 , 0 ,
// WHEEL-SEEN ( -- a ) Variable: MOUSE-WHEEL as far as MOUSE-WHEEL? has given it
VARIABLE WHEEL-SEEN

// (PROW) ( a n row p -- ) a row of pattern p from the string a n: # white ($B0), + black
// ($0F), anything else left as it is
: (PROW) ( a n row p -- )
    2SWAP 16 MIN 0 ?DO                          ( row p a )
        DUP I + C@
        DUP 35 = $B0 AND  SWAP 43 = $0F AND  OR // # $B0, + $0F, else 0
        ?DUP IF I 4 PICK 4 PICK PATTERN-PIXEL! THEN
    LOOP  DROP 2DROP ;
// (PMASK) ( mask colour row p -- ) the pixels of a row of pattern p in the colour:
// those whose bit is 1 in mask, bit 15 the column 0
: (PMASK) ( mask colour row p -- )
    16 0 DO
        3 PICK  $8000 I RSHIFT AND IF  2 PICK I 3 PICK 3 PICK PATTERN-PIXEL!  THEN
    LOOP  2DROP 2DROP ;
// (ARROW) ( -- a ) the arrow: 16 rows of two cells, the white pixels and the black
// edge, bit 15 the column 0
CREATE (ARROW)
    $0000 , $8000 ,   $0000 , $C000 ,   $4000 , $A000 ,   $6000 , $9000 ,
    $7000 , $8800 ,   $7800 , $8400 ,   $7C00 , $8200 ,   $7E00 , $8100 ,
    $7F00 , $8080 ,   $7F80 , $8040 ,   $7C00 , $83E0 ,   $6C00 , $9200 ,
    $4600 , $A900 ,   $0600 , $C900 ,   $0300 , $8480 ,   $0000 , $0300 ,
// MOUSE-ARROW ( p -- ) an arrow into pattern p: white with a black edge, its tip at
// column 0, row 0 (the hot spot 0 0)
: MOUSE-ARROW ( p -- )
    0 OVER PATTERN-FILL
    16 0 DO
        I 2* CELLS (ARROW) +                    ( p a )
        DUP @  $B0 I 4 PICK (PMASK)             // white
        CELL+ @  $0F I 3 PICK (PMASK)           // black
    LOOP  DROP ;
// MOUSE-POINTER ( p hx hy -- ) sprite 0 the pointer: pattern p, its pixel hx hy (column,
// row) at MOUSE-X MOUSE-Y; shown, and the mouse followed
: MOUSE-POINTER ( p hx hy -- )
    MOUSE-HOT CELL+ !  MOUSE-HOT !
    MOUSE-X @ MOUSE-HOT @ -  MOUSE-Y @ MOUSE-HOT CELL+ @ -  ROT 0 SPRITE
    3 MOUSE-FLAGS ! ;
// MOUSE-ON ( -- ) follow the mouse and show its pointer (an arrow, pattern 31, as
// sprite 0) in the middle of the screen
: MOUSE-ON ( -- )
    0 MOUSE-FLAGS !
    639 $770C28 !  479 $770C2C !            // how far MOUSE-X and MOUSE-Y go
    320 MOUSE-X !  240 MOUSE-Y !  0 MOUSE-BUTTONS !
    0 MOUSE-WHEEL !  0 WHEEL-SEEN !
    KBD-IO 12 + @ DROP  KBD-IO 16 + @ DROP  // what it did before: gone
    MOUSE-CLICKS MOUSE-SEEN 3 CELLS MOVE
    31 MOUSE-ARROW  31 0 0 MOUSE-POINTER ;
// MOUSE-OFF ( -- ) the mouse no longer followed, the pointer (sprite 0) hidden
: MOUSE-OFF ( -- )  0 MOUSE-FLAGS !  0 SPRITE-OFF ;
// MOUSE-HIDE ( -- ) hide the pointer; the mouse is still followed
: MOUSE-HIDE ( -- )  1 MOUSE-FLAGS !  0 SPRITE-OFF ;
// MOUSE-SHOW ( -- ) show the pointer again (after MOUSE-HIDE)
: MOUSE-SHOW ( -- )  3 MOUSE-FLAGS !  0 SPRITE-ON ;
// MOUSE@ ( -- x y buttons ) where the pointer is, and the buttons held now (bit 0 left,
// 1 right, 2 middle)
: MOUSE@ ( -- x y buttons )  MOUSE-X @ MOUSE-Y @ MOUSE-BUTTONS @ ;
// MOUSE-XY! ( x y -- ) put the pointer at x y (kept on the screen by the next move)
: MOUSE-XY! ( x y -- )  0 MAX 479 MIN MOUSE-Y !  0 MAX 639 MIN MOUSE-X ! ;
// MOUSE-CELL ( -- col row ) the text cell under the pointer (col 0 .. 79, row 0 .. 59)
: MOUSE-CELL ( -- col row )  MOUSE-X @ 8 /  MOUSE-Y @ 8 / ;
// MOUSE-BUTTON? ( n -- f ) button n (0 left, 1 right, 2 middle) is held down now
: MOUSE-BUTTON? ( n -- f )  1 SWAP LSHIFT MOUSE-BUTTONS @ AND 0<> ;
// MOUSE-CLICK? ( n -- f ) button n (0 left, 1 right, 2 middle) went down since the last
// MOUSE-CLICK? n (or MOUSE-ON); the frame interrupt counts the presses, so none is
// lost however late this asks
: MOUSE-CLICK? ( n -- f )
    0 MAX 2 MIN CELLS  DUP MOUSE-CLICKS + @  SWAP MOUSE-SEEN +   ( c a )
    2DUP @ <> >R ! R> ;
// MOUSE-WHEEL? ( -- n ) the wheel, one of its clicks after the other: 1 up (away from
// you), -1 down, 0 no more. The frame interrupt counts them, so none is lost
: MOUSE-WHEEL? ( -- n )
    MOUSE-WHEEL @ WHEEL-SEEN @ -  -1 MAX 1 MIN  DUP WHEEL-SEEN +! ;
// WHEEL-SKIP ( -- ) the clicks of the wheel up to now forgotten
: WHEEL-SKIP ( -- )  MOUSE-WHEEL @ WHEEL-SEEN ! ;

SPRITES-OFF  0 SPRITE-IO !              // COLD: no sprites, no HOLD, no interrupt
COLLISIONS 2DROP  SPRITES-OVER? DROP    // and no old findings

FORTH-WORDLIST SET-CURRENT             // the rest into FORTH again

// ================================================================ the FORTH heap
// ALLOCATE, FREE and RESIZE (FORTH 2012's memory-allocation words) in the FORTH heap,
// FORTH-HEAP @ .. LISP-HEAP @ (memory.md; DICT-LIMIT! and LISP-LIMIT! move its ends).
// It is a row of blocks, each on a 16-byte line: a header of 16 bytes (the block's
// size, the header too, a multiple of 16, bit 0 set while it is in use; HEAP-MAGIC),
// then the data. FREE joins a block with its free neighbours, so two free blocks never
// touch and the empty heap is one free block: the kernel (heap_init, fheap_check)
// knows it so. No lock for the tasks: these words never PAUSE. The break key (Ctrl-C)
// waits until they are done (BREAK-OFF, BREAK-ON).

SYSTEM-WORDLIST SET-CURRENT             // the heap's own words into SYSTEM
// HEAP-MAGIC ( -- x ) the second cell of every header of the FORTH heap
$A110CA7E CONSTANT HEAP-MAGIC
// HEAP-LO ( -- a ) the FORTH heap's start: its first block
: HEAP-LO ( -- a )  FORTH-HEAP @ ;
// HEAP-HI ( -- a ) the FORTH heap's end (LISP-HEAP)
: HEAP-HI ( -- a )  LISP-HEAP @ ;
// HEAP-SIZE ( b -- u ) the size of block b, its header too
: HEAP-SIZE ( b -- u )  @ -16 AND ;
// HEAP-USED? ( b -- f ) block b is in use
: HEAP-USED? ( b -- f )  @ 1 AND 0<> ;
// HEAP-NEXT ( b -- b' ) the block after b
: HEAP-NEXT ( b -- b' )  DUP HEAP-SIZE + ;
// HEAP-OK? ( b -- f ) block b's header is whole: the magic, a size of 16 or more
: HEAP-OK? ( b -- f )  DUP CELL+ @ HEAP-MAGIC =  SWAP HEAP-SIZE 16 U>= AND ;
// HEAP-BYTES ( u -- n ) a block's size for u bytes of data (0: too large)
: HEAP-BYTES ( u -- n )  DUP $7FFFFF00 U> IF DROP 0 EXIT THEN  31 + -16 AND ;
// HEAP-FIND ( a -- prev b true | false ) the block whose data is at a, and the block
// before it (0: none); false when a is no block's data or the heap is damaged
: HEAP-FIND ( a -- prev b true | false )
    16 - >R  0 HEAP-LO
    BEGIN DUP HEAP-HI U< WHILE
        DUP HEAP-OK? 0= IF 2DROP R> DROP FALSE EXIT THEN
        DUP R@ = IF R> DROP TRUE EXIT THEN
        NIP DUP HEAP-NEXT
    REPEAT 2DROP R> DROP FALSE ;
// HEAP-JOIN ( b -- ) free block b and the block after it, when that is free too: one
: HEAP-JOIN ( b -- )
    DUP HEAP-NEXT DUP HEAP-HI U< IF
        DUP HEAP-USED? 0= IF  @ SWAP +!  EXIT THEN
    THEN 2DROP ;
// HEAP-SPLIT ( b n -- ) block b (n or more bytes) keeps n bytes, free; the rest after
// it becomes a free block (when it is 16 bytes or more)
: HEAP-SPLIT ( b n -- )
    OVER HEAP-SIZE OVER -  DUP 16 U< IF 2DROP DROP EXIT THEN
    >R 2DUP SWAP !  +  R> OVER !  HEAP-MAGIC SWAP CELL+ ! ;
// HEAP-ROOM ( b -- u ) block b's size, with the block after it when that is free
: HEAP-ROOM ( b -- u )
    DUP HEAP-SIZE  SWAP HEAP-NEXT  DUP HEAP-HI U< IF
        DUP HEAP-USED? IF DROP ELSE HEAP-SIZE + THEN
    ELSE DROP THEN ;
// (CONS-L) ( -- x ) the CONS heap's pointer L: the next cell + 1 (tagged)
CODE (CONS-L) ( -- x )  DUP, T L MOVR,  END-INLINE
// (CONS-HLIM) ( -- x ) the CONS heap's limit HLIM: the last L at which CONS allocates
CODE (CONS-HLIM) ( -- x )  DUP, T HLIM MOVR,  END-INLINE
// (HEAP-USED) ( -- a ) Variable: HEAP-STATS counts the bytes in use there
VARIABLE (HEAP-USED)
// (HEAP-N) ( -- a ) Variable: HEAP-STATS counts the blocks in use there
VARIABLE (HEAP-N)
// (HEAP-FREE) ( -- a ) Variable: HEAP-STATS counts the bytes free there
VARIABLE (HEAP-FREE)
// (HEAP-BIG) ( -- a ) Variable: HEAP-STATS finds the largest free block there
VARIABLE (HEAP-BIG)
// (ALLOCATE) ( u -- a ior ) ALLOCATE's work: the first free block that is large enough
: (ALLOCATE) ( u -- a ior )
    HEAP-BYTES ?DUP 0= IF 0 -59 EXIT THEN  >R  HEAP-LO
    BEGIN DUP HEAP-HI U< WHILE
        DUP HEAP-OK? 0= IF R> 2DROP 0 -59 EXIT THEN
        DUP @ DUP 1 AND 0= SWAP R@ U>= AND IF
            DUP R> HEAP-SPLIT  1 OVER +!  16 + 0 EXIT THEN
        HEAP-NEXT
    REPEAT DROP R> DROP 0 -59 ;
// (HEAP-FREE!) ( a -- ior ) FREE's work: the block free, joined with its neighbours
: (HEAP-FREE!) ( a -- ior )
    HEAP-FIND 0= IF -60 EXIT THEN
    DUP HEAP-USED? 0= IF 2DROP -60 EXIT THEN
    DUP @ 1- OVER !  DUP HEAP-JOIN
    OVER IF OVER HEAP-USED? 0= IF DROP HEAP-JOIN 0 EXIT THEN THEN
    2DROP 0 ;
// (RESIZE) ( a u -- a' ior ) RESIZE's work
: (RESIZE) ( a u -- a' ior )
    DUP HEAP-BYTES ?DUP 0= IF DROP -61 EXIT THEN  >R
    OVER HEAP-FIND 0= IF R> 2DROP -61 EXIT THEN  NIP
    DUP HEAP-USED? 0= IF R> 2DROP DROP -61 EXIT THEN
    DUP HEAP-ROOM R@ U>= IF
        NIP  DUP @ 1- OVER !  DUP HEAP-JOIN  DUP R> HEAP-SPLIT  1 SWAP +!  0 EXIT THEN
    R> DROP  HEAP-SIZE 16 - OVER MIN >R
    (ALLOCATE) IF R> 2DROP -61 EXIT THEN
    2DUP R> MOVE  SWAP (HEAP-FREE!) DROP 0 ;
FORTH-WORDLIST SET-CURRENT

// ALLOCATE ( u -- a ior ) u bytes of the FORTH heap, at a (on a 16-byte line; not
// cleared); ior 0, else -59 (no room: a is 0). The first free block that is large
// enough is taken
: ALLOCATE ( u -- a ior )  BREAK-OFF (ALLOCATE) BREAK-ON ;
// FREE ( a -- ior ) the block of ALLOCATE at a back to the FORTH heap, joined with its
// free neighbours; ior 0, else -60 (a is not a block in use)
: FREE ( a -- ior )  BREAK-OFF (HEAP-FREE!) BREAK-ON ;
// RESIZE ( a u -- a' ior ) the block of ALLOCATE at a with room for u bytes: in place
// when it can grow into the free block after it (or shrinks), else a new block a' with
// the data copied and a freed. ior 0, else -61 (a stays as it was)
: RESIZE ( a u -- a' ior )  BREAK-OFF (RESIZE) BREAK-ON ;
// HEAP-CHECK ( -- b | 0 ) the first block of the FORTH heap whose header is not whole
// (0: none, the heap is sound)
: HEAP-CHECK ( -- b | 0 )
    HEAP-LO BEGIN DUP HEAP-HI U< WHILE
        DUP HEAP-OK? 0= IF EXIT THEN  HEAP-NEXT
    REPEAT DROP 0 ;
// HEAP-STATS ( -- used n free big ) the FORTH heap: the bytes of data in its n blocks in
// use, the bytes free and the largest free block's (up to a damaged block: HEAP-CHECK)
: HEAP-STATS ( -- used n free big )
    0 (HEAP-USED) !  0 (HEAP-N) !  0 (HEAP-FREE) !  0 (HEAP-BIG) !
    HEAP-LO BEGIN DUP HEAP-HI U< WHILE
        DUP HEAP-OK? 0= IF DROP HEAP-HI ELSE
            DUP HEAP-SIZE 16 -  OVER HEAP-USED? IF
                (HEAP-USED) +!  1 (HEAP-N) +!
            ELSE DUP (HEAP-FREE) +!  (HEAP-BIG) @ MAX (HEAP-BIG) ! THEN
            HEAP-NEXT THEN
    REPEAT DROP
    (HEAP-USED) @ (HEAP-N) @ (HEAP-FREE) @ (HEAP-BIG) @ ;
// LISP-USED ( -- u size n ) the Lisp heap: the bytes CONS (and Scheme's ALLOC) took of
// size; n 1: the whole heap is one space (HLIM at its end), n 2: Scheme's, the space in
// use, half of it (HEAP-INIT)
: LISP-USED ( -- u size n )
    (CONS-L) 1-  $770000 HEAP-HI -
    (CONS-HLIM) $770000 7 - = IF  SWAP HEAP-HI - SWAP 1 EXIT THEN
    2/ -8 AND >R  HEAP-HI  OVER HEAP-HI R@ + U>= IF R@ + THEN  -  R> 2 ;
// NO-SCHEME ( -- ) for the startup block: no Lisp heap. LISP-LIMIT! at its end
// ($770000, HEAP_END), so the FORTH heap has all the free memory after the dictionary;
// a CONS traps at once (-257), Scheme's LOAD refuses (its heap too small). THROW -279 /
// -274 when a heap is in use already (as LISP-LIMIT!)
: NO-SCHEME ( -- )  $770000 LISP-LIMIT! ;
// .MEMORY ( -- ) the dictionary, the FORTH heap (its blocks in use and their bytes, the
// bytes free, the largest free block) and the Lisp heap (what CONS took)
: .MEMORY ( -- )
    BASE @ >R  DECIMAL
    CR ." dictionary  " HERE HEX U. DECIMAL UNUSED U. ." bytes free"
    CR ." FORTH heap  " HEAP-LO HEX U. ." .. " HEAP-HI U. DECIMAL
    HEAP-STATS 2SWAP U. ." blocks, " U. ." bytes in use, "
    SWAP U. ." free, the largest block " U.
    HEAP-CHECK ?DUP IF CR ." FORTH heap damaged at " HEX U. DECIMAL THEN
    CR ." Lisp heap   " HEAP-HI HEX U. ." .. " $770000 U. DECIMAL
    $770000 HEAP-HI - U. ." bytes, "  LISP-USED 2 = IF ." Scheme's space: " THEN
    SWAP U. ." in use of " U.  R> BASE ! ;

// ================================================================ the fast transfer
// u bytes from the PC (tools/put.py) at SERIAL-FAST baud, in pieces of 128 KB, each
// with its CRC-32; a piece that did not arrive whole comes again. The serial port's
// queue holds only 64 bytes (0.24 ms), so the bytes are taken by polling, with the
// port's interrupt off, and no other task runs meanwhile.
//
//   the board                               the PC
//   "send fast 2625000 baud", then both take that speed
//   R, every 0.1 s until a byte comes       a piece: its CRC-32 (4 bytes), its bytes
//   K: it is right and put away             the next one
//   N: it is not                            the same one again
//   E: over (five times wrong, nothing for 3 s, xt's error)
//   after the last K, or E: 115,200 baud again, both
COMPUTER-WORDLIST SET-CURRENT
// UART-READ ( a n ticks -- left ) n bytes from the serial port to a, by polling (turn
// its interrupt off first); left of them did not come: none came for that many ticks
CODE UART-READ ( a n ticks -- left )
    R3 T MOVR, DROP,  R1 T MOVR, DROP,  R2 T MOVR,
    R0 UART-IO LDA,  R8 BOARD-IO 8 + LDA,  R7 8 MOVI2,  R6 R8 LDR,
    BEGIN,  R1 0 CMPI2, NE WHILE,
        R5 R8 LDR,  R4 R0 LDR,  R9 R4 R7 LSR3,  R9 0 CMPI2,
        NE IF,  R4 R2 STRB,  R2 INCR,  R1 DECR,  R6 R5 MOV2,
        ELSE,  R5 R6 SUB2,  R5 R3 CMP2,  HS IF,  T R1 MOVR,  RET,  THEN,
        THEN,
    REPEAT,
    T R1 MOVR,
    RET,
END-CODE
// SERIAL-FAST ( -- u ) the fast transfer's baud: 16 ticks a bit, the serial port's least
: SERIAL-FAST ( -- u )  CPU-HZ 16 / ;
SYSTEM-WORDLIST SET-CURRENT
// /PIECE ( -- u ) SERIAL-GET: the bytes of a piece
131072 CONSTANT /PIECE
// SG-BUF ( -- a ) SERIAL-GET: its memory, a piece's CRC-32 and the piece
VARIABLE SG-BUF
// SG-XT ( -- a ) SERIAL-GET: the word that takes a piece
VARIABLE SG-XT
// SG-LEFT ( -- a ) SERIAL-GET: the bytes still to come
VARIABLE SG-LEFT
// SG-SAY ( c -- ) SERIAL-GET: a byte to the PC, without the output queue
: SG-SAY ( c -- )  BEGIN UART-IO 4 + @ 2 AND 0= UNTIL  UART-IO ! ;
// SG-SENT ( -- ) SERIAL-GET: waits until the last byte is out
: SG-SENT ( -- )  BEGIN UART-IO 4 + @ 4 AND UNTIL ;
// SG-DRAIN ( -- ) SERIAL-GET: what still comes, away, until 5 ms without a byte (or
// two pieces: a line that never rests)
: SG-DRAIN ( -- )
    2 0 DO SG-BUF @ /PIECE 210000 UART-READ IF UNLOOP EXIT THEN LOOP ;
// SG-START ( -- ) SERIAL-GET: tells the PC that the board is fast now, until it sends
: SG-START ( -- )
    30 0 DO [CHAR] R SG-SAY  CYCLES
        BEGIN UART-IO 4 + @ 1 AND IF DROP UNLOOP EXIT THEN
            CYCLES OVER - 4200000 U< 0= UNTIL DROP
    LOOP -285 THROW ;
// SG-PIECE ( n -- ) SERIAL-GET: a piece of n bytes into SG-BUF, right
: SG-PIECE ( n -- )
    5 0 DO
        SG-BUF @ OVER 4 + 126000000 UART-READ              ( n left )
        2DUP 4 - = IF -285 THROW THEN                      // nothing at all
        0= IF SG-BUF @ 4 + OVER CRC32 SG-BUF @ @ =
            IF DROP UNLOOP EXIT THEN THEN
        SG-DRAIN  [CHAR] N SG-SAY
    LOOP -285 THROW ;
// SG-RUN ( -- ) SERIAL-GET: all the pieces
: SG-RUN ( -- )
    SG-START
    BEGIN SG-LEFT @ WHILE
        SG-LEFT @ /PIECE MIN  DUP SG-PIECE
        SG-BUF @ 4 + OVER SG-XT @ EXECUTE
        NEGATE SG-LEFT +!  [CHAR] K SG-SAY
    REPEAT ;
FORTH-WORDLIST SET-CURRENT
// SERIAL-GET ( u xt -- ior ) u bytes from the PC, fast (tools/put.py): xt ( a n -- )
// takes each piece of up to 128 KB; it prints nothing. ior -285: the PC does not send,
// -59: no room, else what xt threw
: SERIAL-GET ( u xt -- ior )
    OVER 0= IF 2DROP 0 EXIT THEN
    SG-XT !  SG-LEFT !
    /PIECE 4 + ALLOCATE ?DUP IF NIP EXIT THEN SG-BUF !
    BASE @ DECIMAL  CR ." send fast " SERIAL-FAST . ." baud" CR  BASE !
    BEGIN UART-IO 12 + @ 2 AND WHILE PAUSE REPEAT          // the output queue: sent
    0 UART-IO 12 + !  SG-SENT  UART-IO 8 + @  16 UART-IO 8 + !
    ['] SG-RUN CATCH                                       ( div ior )
    DUP IF SG-DRAIN [CHAR] E SG-SAY THEN
    SG-SENT  SWAP UART-IO 8 + !
    SG-DRAIN  24 UART-IO 4 + !  1 UART-IO 12 + !
    SG-BUF @ FREE DROP ;

// ================================================================ tasks
// The task words (tasks.md): cooperative, round robin, as polyFORTH has them. A task is
// named by its UP (its user area + $80): TASK and TERMINAL make one, ACTIVATE gives it
// its code, PAUSE (kernel) goes round the ring. The user area's offsets: memmap.inc
// (U_...); HIS reaches another task's copy of a user variable.

// OPERATOR ( -- task ) the task COLD makes: the interpreter on the screen and the
// serial port; its user area is in the system area, at SYSTEM + $1A00 (memmap.inc;
// until 2026-12-15 at SYSTEM + $1000)
$771A80 CONSTANT OPERATOR
// (USER) ( off "name" -- ) a user variable at UP + off: name gives its address in the
// running task's user area
: (USER) ( off "name" -- )  CREATE , DOES> @ UP@ + ;
// STATUS ( -- a ) User variable: 1 the task is awake, 0 asleep (WAKE, SLEEP, STOP)
-128 (USER) STATUS
// LINK ( -- a ) User variable: the next task's UP; the tasks are a ring through it
-124 (USER) LINK
// S0 ( -- a ) User variable: PSP when the parameter stack is empty
-92 (USER) S0
// R0 ( -- a ) User variable: RSP when the return stack is empty
-88 (USER) R0
// 'LSP ( -- a ) User variable: LSP, the Lisp stack's pointer, while the task does
// not run; PAUSE keeps it, with LSPL and LSPH
24 (USER) 'LSP
// L0 ( -- a ) User variable: the end of the task's Lisp stack, where it is empty (0:
// the task has none). Scheme's L-STACK sets it, its GC scans every task's stack
36 (USER) L0
// 'LSTACK ( -- a ) User variable: the Lisp stack's memory when it came from the
// FORTH heap (Scheme's LISP-STACK), 0 when not: KILL FREEs it with the task
40 (USER) 'LSTACK
// HIS ( task user -- a ) that task's copy of a user variable: TIMER BASE HIS @
: HIS ( task user -- a )  UP@ - + ;
// #USER ( -- a ) Variable: the next free offset from UP in the user area (USER)
VARIABLE #USER  52 #USER !
// USER ( "name" -- ) a new user variable: the next free cell of every task's user area
// (up to 83 of them; ABORT" when it is full)
: USER ( "name" -- )
    #USER @ 380 > ABORT" the user area is full"  #USER @ (USER)  4 #USER +! ;
// U! ( x task off -- ) x into the cell at UP + off of the task
: U! ( x task off -- )  + ! ;
// (HALTED) ( -- ) a task's code when there is none: asleep for good
: (HALTED) ( -- )  BEGIN STOP AGAIN ;
// BUILD ( task -- ) its user area again: asleep, the stacks empty with their limits
// (from S0 and R0: a parameter stack of 1 KB, a return stack of 1 KB), BASE 10, HLD,
// no CATCH, no wait in MS, no BREAK-OFF, no Lisp stack (one from the FORTH heap FREEd: 'LSTACK); the search order,
// 'KEY and 'EMIT as OPERATOR's
: BUILD ( task -- )
    >R  0 R@ 48 U!  0 R@ 44 U!  0 R@ -128 U!  0 R@ -112 U!  10 R@ -84 U!  0 R@ -80 U!  0 R@ -32 U!
    R@ -92 + @  DUP R@ -120 U!  DUP 1+ R@ -104 U!  1023 - R@ -108 U!
    R@ -88 + @  DUP R@ -116 U!  DUP 1+ R@ -96 U!  767 - R@ -100 U!
    R@ -44 + @ R@ -48 U!                  // HLD: at 'HOLD
    OPERATOR -28 + R@ -28 + 40 MOVE       // CURRENT, #ORDER, CONTEXT
    OPERATOR 12 + R@ 12 + 8 MOVE          // 'KEY, 'EMIT
    R@ 40 + @ ?DUP IF FREE DROP THEN      // its Lisp stack from the heap
    R> 24 + 20 0 FILL ;                   // the Lisp stack: none
// (TASK) ( bufs "name" -- task ) CREATE name with a task area from the FORTH heap
// (ALLOCATE): the user area, bufs bytes of buffers, a return stack and a parameter stack
// of 1 KB each; S0, R0, its name set, the task put into the ring after OPERATOR. name
// gives the task's UP
: (TASK) ( bufs "name" -- task )
    DUP 2560 +  DUP ALLOCATE ABORT" TASK: no room in the FORTH heap"
    DUP ROT 0 FILL  $80 + SWAP
    OVER 384 + + 1020 +  2DUP SWAP R0 HIS !  1024 + OVER S0 HIS !
    >R CREATE R@ ,  $770068 @ R@ 20 U!  R> // NAME: the xt of name
    OPERATOR LINK HIS @ OVER LINK HIS !  DUP OPERATOR LINK HIS !
    DOES> ( -- task )  @ ;
// TASK ( "name" -- ) a background task: its user area, HOLD and PAD (128 bytes each,
// for number output), its stacks; in the ring, asleep. name gives its UP
: TASK ( "name" -- )
    256 (TASK)  DUP 512 +  2DUP SWAP -44 U!  OVER -36 U!  BUILD ;
// TERMINAL ( "name" -- ) a task that can run the interpreter: as TASK, with a TIB,
// WORD's buffer, HOLD and PAD of 256 bytes each
: TERMINAL ( "name" -- )
    1024 (TASK)  DUP 384 + OVER -64 U!  DUP 640 + OVER -40 U!
    DUP 1152 + OVER -44 U!  DUP 1152 + OVER -36 U!  BUILD ;
// ACTIVATE ( task -- ) the rest of the definition becomes the task's code, on its empty
// stacks; it starts at its next turn (awake). When the code ends, the task sleeps for
// good. Not for the running task
: ACTIVATE ( task -- )
    R> SWAP  DUP UP@ = ABORT" ACTIVATE: the running task"
    DUP -88 + @  0 OVER !  ['] (HALTED) OVER 4 - !  ROT OVER 8 - !
    12 - OVER -116 U!                      // R: the code, then (HALTED)
    DUP -92 + @  0 OVER !  0 OVER 4 - !  8 - OVER -120 U!   // T, S
    0 OVER -112 U!  0 OVER -32 U!  0 OVER 44 U!  // FP, HANDLER, U_MS
    0 OVER 48 U!  WAKE ;                   // U_NOBRK: the break key works
// HALT ( task -- ) the task stops for good: its code becomes (HALTED), at its next turn
: HALT ( task -- )  ACTIVATE (HALTED) ;
// (UNHOOK) ( task a -- task ) the cell at a, when it names the task, 0
: (UNHOOK) ( task a -- task )  2DUP @ = IF 0 SWAP ! ELSE DROP THEN ;
// KILL ( task -- ) the task out of the ring, its area and its Lisp stack ('LSTACK)
// back to the FORTH heap (FREE): it never runs again. Not OPERATOR, not the running task. KEY's and EMIT's waits and the
// facilities it holds are let go. Its name stays, but names no task any more: FORGET it
// or make it again (TASK)
: KILL ( task -- )
    DUP OPERATOR = ABORT" KILL: OPERATOR"  DUP UP@ = ABORT" KILL: the running task"
    OPERATOR BEGIN DUP LINK HIS @ 2 PICK <> WHILE
        LINK HIS @  DUP OPERATOR = ABORT" KILL: not a task" REPEAT
    OVER LINK HIS @ SWAP LINK HIS !        // the task before it links past it
    $770010 (UNHOOK) $770014 (UNHOOK)      // IN-WAIT, OUT-WAIT
    $77003C (UNHOOK) $770040 (UNHOOK) $770044 (UNHOOK)   // SCREEN SERIAL KEYS
    DUP 'LSTACK HIS @ ?DUP IF FREE DROP THEN               // its Lisp stack
    $80 - FREE ABORT" KILL: its area is not in the FORTH heap" ;
// SCREEN ( -- a ) Facility: the screen (the task that owns it, 0: free; GET, RELEASE)
$77003C CONSTANT SCREEN
// SERIAL ( -- a ) Facility: the serial port's output
$770040 CONSTANT SERIAL
// KEYS ( -- a ) Facility: the input (the keyboard, the serial port)
$770044 CONSTANT KEYS
// GET ( facility -- ) own the facility: at once when it is free or ours, else PAUSE
// until it is
: GET ( facility -- )
    BEGIN DUP @ DUP 0<> SWAP UP@ <> AND WHILE PAUSE REPEAT  UP@ SWAP ! ;
// RELEASE ( facility -- ) free the facility, if the running task owns it
: RELEASE ( facility -- )  DUP @ UP@ = IF 0 SWAP ! ELSE DROP THEN ;
// .NAME ( xt -- ) the name of a word
: .NAME ( xt -- )  DUP 4 - @ 27 RSHIFT TUCK - 4 - SWAP TYPE ;
// TASK-NAME ( task -- a n ) the task's name: of TASK name (NAME), OPERATOR's
: TASK-NAME ( task -- a n )
    20 + @ ?DUP IF DUP 4 - @ 27 RSHIFT TUCK - 4 - SWAP ELSE S" OPERATOR" THEN ;
// .TASK ( task -- ) one line: the task's name, awake or asleep, its Lisp stack
: .TASK ( task -- )
    DUP UP@ = IF ." * " ELSE 2 SPACES THEN
    DUP TASK-NAME DUP >R TYPE  16 R> - 0 MAX SPACES
    DUP -128 + @ IF ." awake " ELSE ." asleep" THEN
    36 + @ IF ."  Lisp stack" THEN ;
// .TASKS ( -- ) the ring, from OPERATOR: each task's name, awake or asleep; * the
// running one
: .TASKS ( -- )
    OPERATOR BEGIN CR DUP .TASK  LINK HIS @  DUP OPERATOR = UNTIL DROP ;

// ================================================================ source blocks
// The header of a source block (64 bytes): +0 the magic $900DF00D, +4 the title (32
// characters), +36 the block LOAD goes on with, +40 the shadow block, +44 the version,
// +48 the CRC of the text, +52 last modified (the seconds since 2020-01-01: the block
// write puts the clock there, with the version), +56 the type (a byte: the kind of
// source/file.fb), +57 the format (0 FORTH, 1 Scheme), +58 the flags, +59 .. +63 free. The types:
// 0 an ordinary block, 1 a part of a larger program, 2 a whole application, 4
// documentation; 3 is a directory block's (FILE). TYPE-INDEX finds the blocks of
// one type, APPS the applications.

// SOURCE-BLOCK? ( a -- f ) the block (its buffer a) is a source block
: SOURCE-BLOCK? ( a -- f )  @ $900DF00D = ;
// BLOCK-TYPE! ( n -- ) the type of block SCR: 0 ordinary, 1 a part of a larger program,
// 2 an application, 4 documentation
: BLOCK-TYPE! ( n -- )
    SCR @ BLOCK DUP SOURCE-BLOCK? 0= IF -259 THROW THEN  56 + C! UPDATE ;
// BLOCK-TYPE@ ( u -- n ) the type of block u (-1: not a source block)
: BLOCK-TYPE@ ( u -- n )  BLOCK DUP SOURCE-BLOCK? IF 56 + C@ ELSE DROP -1 THEN ;
// BLOCK-FORMAT! ( n -- ) the format of block SCR, the language of its text: 0 FORTH
// (LOAD), 1 Scheme (its (load u), SCM-LOAD; LOAD refuses it: -278)
: BLOCK-FORMAT! ( n -- )
    SCR @ BLOCK DUP SOURCE-BLOCK? 0= IF -259 THROW THEN  57 + C! UPDATE ;
// BLOCK-FORMAT@ ( u -- n ) the format of block u (-1: not a source block)
: BLOCK-FORMAT@ ( u -- n )  BLOCK DUP SOURCE-BLOCK? IF 57 + C@ ELSE DROP -1 THEN ;
// MODIFIED@ ( u -- secs ) when block u was last written: the seconds since 2020-01-01
// (0: never, or not a source block)
: MODIFIED@ ( u -- secs )
    BLOCK DUP SOURCE-BLOCK? IF DUP 44 + @ IF 52 + @ EXIT THEN THEN DROP 0 ;
// TYPE-INDEX ( from to n -- ) a line for each source block from .. to of type n: its
// number, when it was last written, its title
: TYPE-INDEX ( from to n -- )
    -ROT 1+ SWAP ?DO
        I BLOCK DUP SOURCE-BLOCK? IF
            DUP 56 + C@ 2 PICK = IF
                CR I 6 .R 2 SPACES
                DUP 44 + @ IF DUP 52 + @ .STAMP ELSE 19 SPACES THEN
                2 SPACES 4 + 32 TYPE
            ELSE DROP THEN
        ELSE DROP THEN
    LOOP DROP ;
// APPS ( from to -- ) the applications (source blocks of type 2) from .. to
: APPS ( from to -- )  2 TYPE-INDEX ;

// ================================================================ keys
// The keyboard sends the keys without a character as an xterm does (the kernel's
// kbd_special), and a terminal on the serial port sends the same: ESC [ A for Up,
// ESC O P for F1, ESC [ 15 ~ for F5, ... EKEY makes one key of such a sequence.

// K-UP ( -- x ) the key Up, as EKEY gives it
$100 CONSTANT K-UP
// K-DOWN ( -- x ) the key Down
$101 CONSTANT K-DOWN
// K-RIGHT ( -- x ) the key Right
$102 CONSTANT K-RIGHT
// K-LEFT ( -- x ) the key Left
$103 CONSTANT K-LEFT
// K-HOME ( -- x ) the key Home
$104 CONSTANT K-HOME
// K-END ( -- x ) the key End
$105 CONSTANT K-END
// K-INSERT ( -- x ) the key Insert
$106 CONSTANT K-INSERT
// K-DELETE ( -- x ) the key Delete
$107 CONSTANT K-DELETE
// K-PRIOR ( -- x ) the key Page Up
$108 CONSTANT K-PRIOR
// K-NEXT ( -- x ) the key Page Down
$109 CONSTANT K-NEXT
// K-F1 ( -- x ) the key F1; F2 .. F12 follow it: K-F1 n + 1- is Fn
$111 CONSTANT K-F1
// K-WHEEL-UP ( -- x ) what programs that wait for a key or the mouse give for a click of
// the wheel upwards (ED-WAIT, LCARS's EVENT; no key's code)
$1FD CONSTANT K-WHEEL-UP
// K-WHEEL-DOWN ( -- x ) the same, downwards
$1FE CONSTANT K-WHEEL-DOWN
// WHEEL-DIV ( -- a ) Variable: WHEEL-KEY: so many clicks of the wheel are a step (2;
// with 1 each of them is)
VARIABLE WHEEL-DIV   2 WHEEL-DIV !
// WHEEL-REST ( -- a ) Variable: WHEEL-KEY: a click so many milliseconds after the last
// one is a step at once (200)
VARIABLE WHEEL-REST   200 WHEEL-REST !
// WHEEL-LAST ( -- a ) Variable: WHEEL-KEY: when the last click was (MILLIS), its way
// (1, -1), how many came since a step at once
CREATE WHEEL-LAST  0 , 0 , 0 ,
// WHEEL-KEY ( -- x ) a step of the wheel as K-WHEEL-UP or K-WHEEL-DOWN (0: none). The
// first click after a rest, or the other way, is one; then every WHEEL-DIV-th: a mouse
// that sends two clicks for a notch, or a quick turn, does not jump
: WHEEL-KEY ( -- x )
    MOUSE-WHEEL? DUP 0= IF EXIT THEN                       ( d )
    MILLIS @ WHEEL-LAST @ - WHEEL-REST @ U<  MILLIS @ WHEEL-LAST !
    OVER WHEEL-LAST CELL+ @ = AND                          ( d f: it goes on )
    IF WHEEL-LAST 8 + @ 1+ ELSE 0 THEN  WHEEL-LAST 8 + !
    DUP WHEEL-LAST CELL+ !
    WHEEL-LAST 8 + @ WHEEL-DIV @ 1 MAX MOD IF DROP 0 EXIT THEN
    0< IF K-WHEEL-DOWN ELSE K-WHEEL-UP THEN ;

// ESC-TABLE ( -- a ) EKEY's table: the keys of ESC [ n ~, n 0 .. 24 (0: none)
CREATE ESC-TABLE
    0 ,  K-HOME ,  K-INSERT ,  K-DELETE ,  K-END ,  K-PRIOR ,  K-NEXT ,  K-HOME ,
    K-END ,  0 ,  0 ,
    K-F1 ,  K-F1 1 + ,  K-F1 2 + ,  K-F1 3 + ,  K-F1 4 + ,  0 ,
    K-F1 5 + ,  K-F1 6 + ,  K-F1 7 + ,  K-F1 8 + ,  K-F1 9 + ,  0 ,
    K-F1 10 + ,  K-F1 11 + ,
// ESC-LETTERS ( -- a ) EKEY's table: the keys of ESC [ c and ESC O c, c 'A' .. 'S'
CREATE ESC-LETTERS
    K-UP ,  K-DOWN ,  K-RIGHT ,  K-LEFT ,  0 ,  K-END ,  0 ,  K-HOME ,
    0 ,  0 ,  0 ,  0 ,  0 ,  0 ,  0 ,
    K-F1 ,  K-F1 1 + ,  K-F1 2 + ,  K-F1 3 + ,

// DIGIT? ( c -- f ) c is '0' .. '9'
: DIGIT? ( c -- f )  [CHAR] 0 [CHAR] 9 1+ WITHIN ;
// ESC-WAIT ( -- f ) after an ESC: does another byte come (within 3 frames, 50 ms)?
: ESC-WAIT ( -- f )
    FRAMES @
    BEGIN
        KEY? IF DROP TRUE EXIT THEN
        PAUSE
        FRAMES @ OVER - 3 >
    UNTIL
    DROP FALSE ;
// ESC-LETTER ( c -- x ) the key of ESC [ c or ESC O c (0: none)
: ESC-LETTER ( c -- x )
    [CHAR] A -  DUP 0 19 WITHIN IF CELLS ESC-LETTERS + @ ELSE DROP 0 THEN ;
// ESC-CSI ( -- x ) the rest of ESC [ ...: the number, ; and more numbers, the final byte
: ESC-CSI ( -- x )
    0 BEGIN KEY DUP DIGIT? WHILE [CHAR] 0 - SWAP 10 * + REPEAT      ( n c )
    DUP [CHAR] ; = IF DROP BEGIN KEY DUP DIGIT? WHILE DROP REPEAT THEN  // a modifier
    DUP [CHAR] ~ = IF
        DROP DUP 0 25 WITHIN IF CELLS ESC-TABLE + @ ELSE DROP 0 THEN
    ELSE
        NIP DUP $40 < IF DROP 0 ELSE ESC-LETTER THEN
    THEN ;
// EKEY ( -- x ) the next key: a character (0 .. 255), or a key without one: K-UP,
// K-F1, ... (0: a sequence it does not know). ESC alone (nothing after it within
// 50 ms) is 27.
: EKEY ( -- x )
    KEY DUP 27 <> IF EXIT THEN
    ESC-WAIT 0= IF EXIT THEN
    DROP KEY
    DUP [CHAR] [ = IF DROP ESC-CSI EXIT THEN
    DUP [CHAR] O = IF DROP KEY ESC-LETTER EXIT THEN ;

// ================================================================ a word's source block
SYSTEM-WORDLIST SET-CURRENT
// SRC-LOG ( -- a ) which block was compiled where: the last entry's address, the end of
// the log, then up to 1024 entries of LOAD's: HERE, the block (0: none)
CREATE SRC-LOG 8200 ALLOT
SRC-LOG 8 + DUP SRC-LOG !  8 0 FILL   SRC-LOG 8200 + SRC-LOG CELL+ !
SRC-LOG $77010C !                       // from now on LOAD writes it
FORTH-WORDLIST SET-CURRENT
// SOURCE-OF ( xt -- u ) the source block the word xt was LOADed from (0: none: a word of
// the kernel, of a text file, or typed)
: SOURCE-OF ( xt -- u )
    SRC-LOG @ BEGIN 2DUP @ U< WHILE 8 - REPEAT NIP CELL+ @ ;
// LOAD-ERROR ( -- u n ) where the last LOAD ended with an error: the source block (0:
// it had none) and how far its text was read (>IN; 0: not known)
: LOAD-ERROR ( -- u n )  $770144 @ $770148 @ ;

// ================================================================ the editor's words
// from here to EDIT: in the vocabulary EDITOR (ALSO EDITOR finds them)

// EDITOR ( -- ) the vocabulary of the editor's words (ED-...)
VOCABULARY EDITOR
ALSO EDITOR DEFINITIONS

// ================================================================ the screen
// The editor writes the text memory itself (the whole screen is text, the text window
// is all 60 rows and not scrolled): row r, column c at TEXT-RAM + (80 r + c) * 4.

// ED-ATTR ( -- a ) the colours the editor writes in: ink << 24 + paper << 16 (font 0)
VARIABLE ED-ATTR
// ED-X ( -- a ) where the editor writes next: the column
VARIABLE ED-X
// ED-Y ( -- a ) where the editor writes next: the row
VARIABLE ED-Y
// ED-COLOURS ( ink paper -- ) the colours to write in (of the palette)
: ED-COLOURS ( ink paper -- )  16 LSHIFT SWAP 24 LSHIFT OR ED-ATTR ! ;
// The text (the 56 lines and the title) stays green on black; the areas around it
// each have a pastel colour of their own (PALETTE: $VH, brightness and hue):
//   $76 green  $BB pastel blue  $BC lavender  $B2 peach  $B4 pale yellow
//   $BF pink  $B9 pale cyan  $9B periwinkle  $20 dark grey  0 black
// ED-NORMAL ( -- ) write in green on black (the text and the title)
: ED-NORMAL ( -- )  $76 0 ED-COLOURS ;
// ED-HEAD ( -- ) write in black on pastel blue (the header's labels)
: ED-HEAD ( -- )  0 $BB ED-COLOURS ;
// ED-ALERT ( -- ) write in black on pink (CHANGED in the header)
: ED-ALERT ( -- )  0 $BF ED-COLOURS ;
// ED-RULE ( -- ) write in lavender on black (the ruler)
: ED-RULE ( -- )  $BC 0 ED-COLOURS ;
// ED-NUM ( -- ) write in peach on black (the line numbers)
: ED-NUM ( -- )  $B2 0 ED-COLOURS ;
// ED-MARK ( -- ) write in black on pale yellow (the cursor's column and line marked)
: ED-MARK ( -- )  0 $B4 ED-COLOURS ;
// ED-FRAME ( -- ) write in periwinkle on black (the bars around the text)
: ED-FRAME ( -- )  $9B 0 ED-COLOURS ;
// ED-STAT ( -- ) write in pale cyan on dark grey (the status row)
: ED-STAT ( -- )  $B9 $20 ED-COLOURS ;
// ED-BRIGHT ( -- ) write in pale yellow on dark grey (the status row's messages)
: ED-BRIGHT ( -- )  $B4 $20 ED-COLOURS ;
// ED-INPUT ( -- ) write in green on dark grey (a number typed in the status row)
: ED-INPUT ( -- )  $76 $20 ED-COLOURS ;
// ED-KEYNUM ( -- ) write in pink on black (a function key's number)
: ED-KEYNUM ( -- )  $BF 0 ED-COLOURS ;
// ED-KEYNAME ( -- ) write in black on lavender (a function key's name)
: ED-KEYNAME ( -- )  0 $BC ED-COLOURS ;
// ED-GAP ( -- ) write on black (the gaps between the function keys)
: ED-GAP ( -- )  $BC 0 ED-COLOURS ;
// ED-AT ( col row -- ) write there next
: ED-AT ( col row -- )  ED-Y ! ED-X ! ;
// ED-EMIT ( c -- ) the character c at ED-X ED-Y (a control code as a space; past
// column 79 nothing); then the next column
: ED-EMIT ( c -- )
    255 AND DUP BL < IF DROP BL THEN  ED-ATTR @ OR
    ED-X @ 80 < IF ED-Y @ 80 * ED-X @ + CELLS TEXT-RAM + ! ELSE DROP THEN
    1 ED-X +! ;
// ED-TYPE ( a n -- ) a string with ED-EMIT
: ED-TYPE ( a n -- )  0 ?DO DUP I + C@ ED-EMIT LOOP DROP ;
// ED-SPACES ( n -- ) n spaces (none for n < 1)
: ED-SPACES ( n -- )  0 MAX 0 ?DO BL ED-EMIT LOOP ;
// ED-.R ( u w -- ) u in decimal, right-aligned in w columns
: ED-.R ( u w -- )  >R 0 <# #S #> R> OVER - ED-SPACES ED-TYPE ;
// ED-EOL ( -- ) spaces to the end of the row
: ED-EOL ( -- )  80 ED-X @ - ED-SPACES ;

// ================================================================ the block
// The editor works on a copy of the block (ED-BUF): F2 writes it back, F3 takes the
// block again. A source block: a header of 64 bytes (+0 $900DF00D, +4 the title, 32
// characters, +36 the block LOAD goes on with, +40 the shadow block, +44 the
// version, +52 last modified, +56 the type), then 56 lines of 72 characters.
//
// Source blocks are even, shadow blocks odd: block u's shadow block is mostly u + 1.
// A new even block gets u + 1 as its shadow block; a block with none (0) still has
// one for F10: an even block u + 1, an odd block u - 1, the source block it documents.
// F11 sets another one, F10 goes there (and back), Page Up / Page Down step by 2, so
// they stay with the source blocks (or with the shadow blocks).

// ED-BUF ( -- a ) the copy of the block being edited, 4 KB
CREATE ED-BUF 4096 ALLOT
// ED-SCREEN ( -- a ) the screen as EDIT found it (SCREEN-SAVE), 19,224 bytes
CREATE ED-SCREEN 19224 ALLOT
// ED-BLK ( -- a ) the block being edited
VARIABLE ED-BLK
// ED-COL ( -- a ) the cursor in the text: its column, 0 .. 71
VARIABLE ED-COL
// ED-ROW ( -- a ) the cursor in the text: its line, 0 .. 55
VARIABLE ED-ROW
// ED-TCOL ( -- a ) the cursor in the title: 0 .. 31
VARIABLE ED-TCOL
// ED-TITLE? ( -- a ) true: the keys go to the title, false: to the text
VARIABLE ED-TITLE?
// ED-INSERT? ( -- a ) true: a character goes in before the cursor, false: over it
VARIABLE ED-INSERT?
// ED-CHANGED? ( -- a ) true: ED-BUF has changes not written to the card
VARIABLE ED-CHANGED?
// ED-ALL? ( -- a ) true: draw all 56 lines next time (else the cursor's lines only)
VARIABLE ED-ALL?
// ED-OLDROW ( -- a ) the cursor's line when it was drawn last
VARIABLE ED-OLDROW
// ED-DONE? ( -- a ) true: EDIT ends
VARIABLE ED-DONE?
// ED-ARMED? ( -- a ) true: F12 was pressed with changes: once more ends without them
VARIABLE ED-ARMED?
// ED-MSG ( -- a ) the message in the status row: its address and length (2 cells)
CREATE ED-MSG 0 , 0 ,

// ED-SAY ( a n -- ) the message to show in the status row (until the next key)
: ED-SAY ( a n -- )  ED-MSG CELL+ ! ED-MSG ! ;
// ED-CHANGE ( -- ) ED-BUF was changed
: ED-CHANGE ( -- )  TRUE ED-CHANGED? ! ;
// ED-LINE ( l -- a ) line l of ED-BUF
: ED-LINE ( l -- a )  72 * ED-BUF 64 + + ;
// ED-TITLE ( -- a ) the title in ED-BUF (32 characters)
: ED-TITLE ( -- a )  ED-BUF 4 + ;
// ED-SHADOW@ ( -- u ) the shadow block in ED-BUF's header (0: none)
: ED-SHADOW@ ( -- u )  ED-BUF 40 + @ ;
// ED-PARTNER ( -- u ) where F10 goes: the shadow block, or with none the other block of
// the pair (even u: u + 1, odd u: u - 1)
: ED-PARTNER ( -- u )  ED-SHADOW@ ?DUP 0= IF ED-BLK @ 1 XOR THEN ;
// ED-SHADOW? ( -- f ) the block is a shadow block: odd and no shadow block of its own
: ED-SHADOW? ( -- f )  ED-BLK @ 1 AND IF ED-SHADOW@ 0= ELSE FALSE THEN ;
// ED-NEW ( u -- ) ED-BUF a new source block u: the magic, the header 0 (an even block:
// its shadow block u + 1), the title and the text blank
: ED-NEW ( u -- )
    ED-BUF 64 0 FILL  $900DF00D ED-BUF !
    DUP 1 AND IF DROP ELSE 1+ ED-BUF 40 + ! THEN
    ED-TITLE 32 BL FILL  0 ED-LINE 4032 BL FILL ;
// ED-LOAD ( u -- ) block u into ED-BUF (not a source block: a new one), the cursor at
// its start; SCR = u
: ED-LOAD ( u -- )
    DUP BLOCK
    DUP @ $900DF00D = IF
        ED-BUF 4096 MOVE  0 0 ED-SAY
    ELSE
        DROP DUP ED-NEW  S" not a source block: F2 makes it one" ED-SAY
    THEN
    ED-TITLE 32 0 DO DUP I + C@ BL < IF BL OVER I + C! THEN LOOP DROP
    DUP ED-BLK !  SCR !
    0 ED-COL !  0 ED-ROW !  0 ED-TCOL !  FALSE ED-TITLE? !
    FALSE ED-CHANGED? !  TRUE ED-ALL? ! ;
// (ED-SAVE) ( -- ) ED-BUF onto the card as block ED-BLK, then read back (its new
// version and CRC)
: (ED-SAVE) ( -- )
    ED-BLK @ BUFFER ED-BUF SWAP 4096 MOVE UPDATE FLUSH
    ED-BLK @ BLOCK ED-BUF 4096 MOVE ;
// ED-SAVE ( -- ) F2: write the block
: ED-SAVE ( -- )
    ['] (ED-SAVE) CATCH IF
        S" card error: not written" ED-SAY
    ELSE
        FALSE ED-CHANGED? !  S" written" ED-SAY
    THEN
    TRUE ED-ALL? ! ;
// ED-RESTORE ( -- ) F3: the block again as it is on the card (the changes lost)
: ED-RESTORE ( -- )
    ED-BLK @ ['] ED-LOAD CATCH IF DROP S" card error" ED-SAY ELSE S" restored" ED-SAY THEN ;
// ED-GO? ( u -- f ) edit block u instead (refused while there are changes); f: done
: ED-GO? ( u -- f )
    ED-CHANGED? @ IF DROP S" changed: F2 writes, F3 restores" ED-SAY FALSE EXIT THEN
    ['] ED-LOAD CATCH IF DROP S" no such block" ED-SAY FALSE ELSE TRUE THEN ;
// ED-GO ( u -- ) edit block u instead (refused while there are changes)
: ED-GO ( u -- )  ED-GO? DROP ;
// ED-BACK ( -- ) Page Up: the block 2 before (a source block's source block before it)
: ED-BACK ( -- )
    ED-BLK @ 2 - DUP 0< IF DROP S" no block before" ED-SAY ELSE ED-GO THEN ;
// ED-ON ( -- ) Page Down: the block 2 after
: ED-ON ( -- )  ED-BLK @ 2 + ED-GO ;
// ED-FLIP ( -- ) F10: the shadow block, from a shadow block back to its source block;
// the cursor stays on its line and column (a shadow line documents the same line)
: ED-FLIP ( -- )
    ED-ROW @ ED-COL @  ED-PARTNER ED-GO? IF ED-COL ! ED-ROW ! ELSE 2DROP THEN ;

// ================================================================ drawing
// row 0       the header: the block, the title (editable), the next block, changed
// row 1       a ruler over the text, the cursor's column marked
// rows 2..57  the 56 lines: their number, the 72 characters between two bars
// row 58      the status: insert / overwrite, line:column, version, the shadow block
//             (a shadow block: "source", its source block), the type; on the right a
//             message, or when the block was last written
// row 59      the function keys

// ED-TITLE-COL ( -- a ) the screen column of the title's first character (ED-HEADER
// sets it)
VARIABLE ED-TITLE-COL
// ED-HEADER ( -- ) draw row 0
: ED-HEADER ( -- )
    0 0 ED-AT ED-HEAD  S"  BLOCK " ED-TYPE  ED-BLK @ 7 ED-.R  S"   TITLE " ED-TYPE
    ED-X @ ED-TITLE-COL !  ED-NORMAL ED-TITLE 32 ED-TYPE
    ED-HEAD S"   NEXT " ED-TYPE  ED-BUF 36 + @ 7 ED-.R  BL ED-EMIT
    ED-CHANGED? @ IF ED-ALERT S"  CHANGED " ED-TYPE ED-HEAD ELSE S"          " ED-TYPE THEN
    ED-EOL ;
// ED-RULER-CHAR ( i -- c ) the ruler over column i: the tens, + at the fives, dots
: ED-RULER-CHAR ( i -- c )
    1+ DUP 10 MOD 0= IF 10 / 10 MOD [CHAR] 0 + EXIT THEN
    5 MOD 0= IF [CHAR] + ELSE [CHAR] . THEN ;
// ED-RULER ( -- ) draw row 1
: ED-RULER ( -- )
    0 1 ED-AT ED-RULE 4 ED-SPACES
    72 0 DO
        I ED-COL @ = ED-TITLE? @ 0= AND IF ED-MARK ELSE ED-RULE THEN
        I ED-RULER-CHAR ED-EMIT
    LOOP
    ED-RULE ED-EOL ;
// ED-DRAW-LINE ( l -- ) draw line l (screen row l + 2)
: ED-DRAW-LINE ( l -- )
    DUP 2 + 0 SWAP ED-AT
    DUP ED-ROW @ = ED-TITLE? @ 0= AND IF ED-MARK ELSE ED-NUM THEN  DUP 2 ED-.R
    ED-FRAME BL ED-EMIT [CHAR] | ED-EMIT
    ED-NORMAL ED-LINE 72 ED-TYPE
    ED-FRAME [CHAR] | ED-EMIT ED-EOL ;
// ED-.0R ( u w -- ) u in w decimal digits, with leading 0s
: ED-.0R ( u w -- )  >R 0 <# R> 0 ?DO # LOOP #> ED-TYPE ;
// ED-STAMP ( secs -- ) a time stamp (the seconds since 2020-01-01): yyyy-mm-dd hh:mm
: ED-STAMP ( secs -- )
    0 86400 UM/MOD DAYS>DATE
    4 ED-.0R [CHAR] - ED-EMIT 2 ED-.0R [CHAR] - ED-EMIT 2 ED-.0R BL ED-EMIT
    60 / 60 /MOD 2 ED-.0R [CHAR] : ED-EMIT 2 ED-.0R ;
// ED-TYPE-NAME ( n -- a n ) the name of a block type, 5 characters
: ED-TYPE-NAME ( n -- a n )
    DUP 0= IF DROP S" block" EXIT THEN
    DUP 1 = IF DROP S" part " EXIT THEN
    DUP 2 = IF DROP S" app  " EXIT THEN
    4 = IF S" doc  " ELSE S" ?    " THEN ;
// ED-LANG-NAME ( n -- a n ) the name of a block's language (its format), 6 characters
: ED-LANG-NAME ( n -- a n )
    DUP 0= IF DROP S" forth " EXIT THEN  1 = IF S" scheme" ELSE S" ?     " THEN ;
// ED-STATUS ( -- ) draw row 58
: ED-STATUS ( -- )
    0 58 ED-AT ED-STAT
    ED-INSERT? @ IF S"  INS" ELSE S"  OVR" THEN ED-TYPE
    2 ED-SPACES ED-ROW @ 2 ED-.R [CHAR] : ED-EMIT ED-COL @ 2 ED-.0R
    S"   v" ED-TYPE ED-BUF 44 + @ 4 ED-.R
    ED-SHADOW? IF S"   source " ELSE S"   shadow " THEN ED-TYPE ED-PARTNER 5 ED-.R
    2 ED-SPACES ED-BUF 56 + C@ ED-TYPE-NAME ED-TYPE
    BL ED-EMIT ED-BUF 57 + C@ ED-LANG-NAME ED-TYPE
    2 ED-SPACES
    ED-MSG CELL+ @ IF
        ED-BRIGHT ED-MSG 2@ SWAP ED-TYPE
    ELSE
        ED-BUF 44 + @ IF
            S" modified " ED-TYPE ED-BUF 52 + @ ED-STAMP
        ELSE S" never written" ED-TYPE THEN
    THEN  ED-EOL ;
// ED-HOTS ( -- a ) the bottom row's places a click presses a key at: 14 of 3 cells,
// the first column, the column after the last, the key (ED-KEYS fills it)
CREATE ED-HOTS 14 3 * CELLS ALLOT
// ED-#HOTS ( -- a ) how many of ED-HOTS are filled
VARIABLE ED-#HOTS
// ED-HOT ( col x -- ) a click from column col to ED-X (not including it) presses key x
: ED-HOT ( col x -- )
    ED-#HOTS @ 14 < IF
        ED-#HOTS @ 3 * CELLS ED-HOTS + >R
        R@ 2 CELLS + !  R@ !  ED-X @ R> CELL+ !  1 ED-#HOTS +!
    ELSE 2DROP THEN ;
// ED-HOT@ ( col -- x ) the key a click at column col of the bottom row presses (0: none)
: ED-HOT@ ( col -- x )
    ED-#HOTS @ 0 ?DO
        I 3 * CELLS ED-HOTS +  2DUP 2@ SWAP WITHIN IF NIP 2 CELLS + @ UNLOOP EXIT THEN DROP
    LOOP  DROP 0 ;
// ED-FKEY ( a n u -- ) the function key u in the bottom row: its number, its name (a
// click on them presses it)
: ED-FKEY ( a n u -- )
    ED-X @ >R  DUP >R
    ED-KEYNUM DUP 10 < IF 1 ELSE 2 THEN ED-.R  ED-KEYNAME ED-TYPE
    R> 1- K-F1 +  R> SWAP ED-HOT  ED-GAP BL ED-EMIT ;
// ED-KEYS ( -- ) draw row 59
: ED-KEYS ( -- )
    0 59 ED-AT  0 ED-#HOTS !
    S" Title" 1 ED-FKEY  S" Save" 2 ED-FKEY  S" Rest" 3 ED-FKEY  S" Next" 4 ED-FKEY
    S" +Ln" 5 ED-FKEY  S" -Ln" 6 ED-FKEY  S" Type" 7 ED-FKEY  S" Lang" 9 ED-FKEY
    S" Shadow" 10 ED-FKEY  S" Shad#" 11 ED-FKEY  S" Exit" 12 ED-FKEY
    ED-KEYNUM BL ED-EMIT  ED-X @ S" PgUp" ED-TYPE K-PRIOR ED-HOT
    ED-X @ S" /Dn" ED-TYPE K-NEXT ED-HOT  ED-EOL ;      // 80 columns (ED-EMIT cuts the rest)
// ED-DRAW ( -- ) draw what changed: the rows around the text always, the lines all or
// only the cursor's (and the one it left)
: ED-DRAW ( -- )
    ED-HEADER ED-RULER
    ED-ALL? @ IF
        56 0 DO I ED-DRAW-LINE LOOP  ED-KEYS  FALSE ED-ALL? !
    ELSE
        ED-OLDROW @ ED-DRAW-LINE  ED-ROW @ ED-DRAW-LINE
    THEN
    ED-ROW @ ED-OLDROW !  ED-STATUS ;
// ED-CURSOR-XY ( -- col row ) the screen cell of the editor's cursor
: ED-CURSOR-XY ( -- col row )
    ED-TITLE? @ IF ED-TCOL @ ED-TITLE-COL @ + 0 ELSE ED-COL @ 4 + ED-ROW @ 2 + THEN ;
// ED-CURSOR ( -- ) the screen's cursor (KEY shows it) where the editor's is
: ED-CURSOR ( -- )  ED-CURSOR-XY AT-XY ;

// ================================================================ the mouse
// EDIT follows the mouse (MOUSE-ON): a click of the left button puts the cursor on the
// character under the pointer, in the text (a click on a line's number or a bar: the
// line's first or last column) or in the title. ED-WAIT waits for a key or a click,
// so it shows the cursor itself (the cell's FLASH bit, as KEY does).

// ED-K-CLICK ( -- x ) what ED-WAIT gives for a click of the left button (no key's code)
$1FF CONSTANT ED-K-CLICK
// ED-MOUSE-WAS ( -- a ) MOUSE-FLAGS as EDIT found them (put back at the end)
VARIABLE ED-MOUSE-WAS
// ED-CELL ( col row -- a ) the screen cell col row in the text memory
: ED-CELL ( col row -- a )  80 * + CELLS TEXT-RAM + ;
// ED-FLASH ( f -- ) the cursor's cell flashing (true) or not (FLASH: bit 14)
: ED-FLASH ( f -- )
    ED-CURSOR-XY ED-CELL DUP @ $4000 INVERT AND  ROT IF $4000 OR THEN  SWAP ! ;
// ED-WAIT ( -- x ) the next key (EKEY), or ED-K-CLICK for a click of the left button;
// or a click of the wheel (WHEEL-KEY); the cursor flashes meanwhile
: ED-WAIT ( -- x )
    TRUE ED-FLASH
    BEGIN
        KEY? IF FALSE ED-FLASH EKEY EXIT THEN
        0 MOUSE-CLICK? IF FALSE ED-FLASH ED-K-CLICK EXIT THEN
        WHEEL-KEY ?DUP IF FALSE ED-FLASH EXIT THEN
        PAUSE
    AGAIN ;
// ED-CLICK ( -- x ) a click where the pointer is: on the title (row 0) or a line of
// the text (rows 2 .. 57) the cursor there (x 0); on a function key of the bottom row
// (or PgUp, Dn) that key, x; anywhere else nothing (x 0)
: ED-CLICK ( -- x )
    MOUSE-CELL                                          ( col row )
    DUP 0= IF
        DROP ED-TITLE-COL @ -  DUP 0 32 WITHIN IF
            ED-TCOL !  TRUE ED-TITLE? !
        ELSE DROP THEN 0 EXIT
    THEN
    DUP 2 58 WITHIN IF
        2 - ED-ROW !  4 - 0 MAX 71 MIN ED-COL !  FALSE ED-TITLE? ! 0 EXIT
    THEN
    59 = IF ED-HOT@ ELSE DROP 0 THEN ;
// ED-MOUSE-ON ( -- ) EDIT starts: the mouse followed and its pointer shown (where it
// was, when it was already followed), no click from before
: ED-MOUSE-ON ( -- )
    MOUSE-FLAGS @ DUP ED-MOUSE-WAS !
    IF MOUSE-SHOW ELSE MOUSE-ON THEN  0 MOUSE-CLICK? DROP  WHEEL-SKIP ;
// ED-MOUSE-OFF ( -- ) EDIT ends: the mouse as EDIT found it
: ED-MOUSE-OFF ( -- )
    ED-MOUSE-WAS @ DUP 0= IF DROP MOUSE-OFF EXIT THEN
    3 = IF MOUSE-SHOW ELSE MOUSE-HIDE THEN ;

// ================================================================ editing
// ED-PRINTABLE? ( x -- f ) a character that goes into the text (32 .. 126, 160 .. 255)
: ED-PRINTABLE? ( x -- f )  DUP 32 127 WITHIN SWAP 160 256 WITHIN OR ;
// ED-LAST ( a n -- u ) the index after the last character (not a space) of a n
: ED-LAST ( a n -- u )
    BEGIN DUP WHILE 2DUP 1- + C@ BL > IF NIP EXIT THEN 1- REPEAT NIP ;
// ED-HERE ( -- a ) the cursor's character in ED-BUF
: ED-HERE ( -- a )  ED-ROW @ ED-LINE ED-COL @ + ;
// ED-PUT ( c -- ) a character at the cursor (inserted or over it), the cursor on
: ED-PUT ( c -- )
    ED-INSERT? @ IF
        ED-ROW @ ED-LINE 71 + C@ BL <> IF DROP S" the line is full" ED-SAY EXIT THEN
        ED-HERE DUP 1+ 71 ED-COL @ - MOVE
    THEN
    ED-HERE C!  ED-COL @ 1+ 71 MIN ED-COL !  ED-CHANGE ;
// ED-DEL ( -- ) the character at the cursor out, the rest of the line to the left
: ED-DEL ( -- )
    ED-HERE DUP 1+ SWAP 71 ED-COL @ - MOVE  BL ED-ROW @ ED-LINE 71 + C!  ED-CHANGE ;
// ED-BS ( -- ) backspace: the character left of the cursor out (overwrite: blank)
: ED-BS ( -- )
    ED-COL @ 0= IF EXIT THEN
    -1 ED-COL +!  ED-INSERT? @ IF ED-DEL ELSE BL ED-HERE C! ED-CHANGE THEN ;
// ED-BLANK? ( l -- f ) line l all spaces
: ED-BLANK? ( l -- f )  ED-LINE 72 ED-LAST 0= ;
// ED-INS-LINE ( -- ) F5: a blank line at the cursor, the lines below one down (the
// last line must be blank)
: ED-INS-LINE ( -- )
    55 ED-BLANK? 0= IF S" the last line is not blank" ED-SAY EXIT THEN
    ED-ROW @ ED-LINE DUP 72 + 55 ED-ROW @ - 72 * MOVE
    ED-ROW @ ED-LINE 72 BL FILL  ED-CHANGE TRUE ED-ALL? ! ;
// ED-DEL-LINE ( -- ) F6: the cursor's line out, the lines below one up
: ED-DEL-LINE ( -- )
    ED-ROW @ ED-LINE DUP 72 + SWAP 55 ED-ROW @ - 72 * MOVE
    55 ED-LINE 72 BL FILL  ED-CHANGE TRUE ED-ALL? ! ;
// ED-FRESH? ( -- a ) true: ED-ASK shows its first number, the first digit replaces it
VARIABLE ED-FRESH?
// ED-ASK ( a n u0 -- u true | false ) a number typed in the status row after the
// prompt a n, u0 to start with (a digit first replaces it, Backspace edits it): Enter
// takes it, Esc gives up
: ED-ASK ( a n u0 -- u true | false )
    >R  TRUE ED-FRESH? !
    BEGIN
        0 58 ED-AT ED-BRIGHT 2DUP ED-TYPE  ED-INPUT R@ 0 ED-.R
        ED-X @ ED-EOL 58 AT-XY
        EKEY
        DUP 13 = IF DROP 2DROP R> TRUE EXIT THEN
        DUP 27 = IF DROP 2DROP R> DROP FALSE EXIT THEN
        DUP 8 = OVER 127 = OR IF DROP R> 10 / >R ELSE
        DUP DIGIT? IF
            ED-FRESH? @ IF R> DROP 0 >R THEN
            R@ 100000000 < IF [CHAR] 0 - R> 10 * + >R ELSE DROP THEN
        ELSE DROP THEN THEN
        FALSE ED-FRESH? !
    AGAIN ;
// ED-SET ( a n u0 offset -- ) F4, F11: ask for a block number (u0 to start with), into
// the header at offset (a change only when it differs)
: ED-SET ( a n u0 offset -- )
    >R ED-ASK  0 MOUSE-CLICK? DROP  WHEEL-SKIP  // a click while asking: dropped
    IF
        ED-BUF R@ + 2DUP @ <> IF ! ED-CHANGE ELSE 2DROP THEN
    THEN R> DROP ;
// ED-SHADOW-U0 ( -- u ) F11 starts with: the shadow block; none: an even block u + 1
: ED-SHADOW-U0 ( -- u )
    ED-SHADOW@ ?DUP IF EXIT THEN  ED-BLK @ DUP 1 AND IF DROP 0 ELSE 1+ THEN ;
// ED-NEXT-TYPE ( -- ) F7: the block's type, the next one: 0 ordinary, 1 a part, 2 an
// application, 4 documentation, 0 again (3 is a directory's)
: ED-NEXT-TYPE ( -- )
    ED-BUF 56 + DUP C@ 1+ DUP 3 = IF 1+ THEN DUP 4 > IF DROP 0 THEN SWAP C!  ED-CHANGE ;
// ED-NEXT-LANG ( -- ) F9: the block's language (its format), the other one: 0 FORTH,
// 1 Scheme (lisp.md)
: ED-NEXT-LANG ( -- )  ED-BUF 57 + DUP C@ 0= 1 AND SWAP C!  ED-CHANGE ;
// ED-EXIT ( -- ) F12: end (with changes: only when pressed twice)
: ED-EXIT ( -- )
    ED-CHANGED? @ ED-ARMED? @ 0= AND IF
        TRUE ED-ARMED? !  S" not written: F12 again to exit" ED-SAY
    ELSE
        TRUE ED-DONE? !
    THEN ;
// ED-TEXT-KEY ( x -- ) a key for the text
: ED-TEXT-KEY ( x -- )
    DUP K-UP = IF DROP ED-ROW @ IF -1 ED-ROW +! ELSE TRUE ED-TITLE? ! THEN EXIT THEN
    DUP K-DOWN = IF DROP ED-ROW @ 1+ 55 MIN ED-ROW ! EXIT THEN
    DUP K-WHEEL-UP = IF DROP ED-ROW @ 3 - 0 MAX ED-ROW ! EXIT THEN
    DUP K-WHEEL-DOWN = IF DROP ED-ROW @ 3 + 55 MIN ED-ROW ! EXIT THEN
    DUP K-LEFT = IF DROP ED-COL @ 1- 0 MAX ED-COL ! EXIT THEN
    DUP K-RIGHT = IF DROP ED-COL @ 1+ 71 MIN ED-COL ! EXIT THEN
    DUP K-HOME = IF DROP 0 ED-COL ! EXIT THEN
    DUP K-END = IF DROP ED-ROW @ ED-LINE 72 ED-LAST 71 MIN ED-COL ! EXIT THEN
    DUP K-DELETE = IF DROP ED-DEL EXIT THEN
    DUP 13 = IF DROP 0 ED-COL ! ED-ROW @ 1+ 55 MIN ED-ROW ! EXIT THEN
    DUP 9 = IF DROP ED-COL @ 8 + -8 AND 71 MIN ED-COL ! EXIT THEN
    DUP 8 = OVER 127 = OR IF DROP ED-BS EXIT THEN
    DUP ED-PRINTABLE? IF ED-PUT EXIT THEN
    DROP ;
// ED-T-DEL ( -- ) the title's character at the cursor out, the rest to the left
: ED-T-DEL ( -- )
    ED-TITLE ED-TCOL @ + DUP 1+ SWAP 31 ED-TCOL @ - MOVE  BL ED-TITLE 31 + C!  ED-CHANGE ;
// ED-TITLE-KEY ( x -- ) a key for the title (always over the character)
: ED-TITLE-KEY ( x -- )
    DUP K-LEFT = IF DROP ED-TCOL @ 1- 0 MAX ED-TCOL ! EXIT THEN
    DUP K-RIGHT = IF DROP ED-TCOL @ 1+ 31 MIN ED-TCOL ! EXIT THEN
    DUP K-HOME = IF DROP 0 ED-TCOL ! EXIT THEN
    DUP K-END = IF DROP ED-TITLE 32 ED-LAST 31 MIN ED-TCOL ! EXIT THEN
    DUP K-DOWN = OVER 13 = OR IF DROP FALSE ED-TITLE? ! EXIT THEN
    DUP K-DELETE = IF DROP ED-T-DEL EXIT THEN
    DUP 8 = OVER 127 = OR IF DROP ED-TCOL @ IF -1 ED-TCOL +! ED-T-DEL THEN EXIT THEN
    DUP ED-PRINTABLE? IF ED-TITLE ED-TCOL @ + C!  ED-TCOL @ 1+ 31 MIN ED-TCOL !  ED-CHANGE EXIT THEN
    DROP ;
// ED-KEY ( x -- ) a key: a click (ED-K-CLICK; on the bottom row its key), the function keys, Insert, Page Up /
// Down, then the title's or the text's keys
: ED-KEY ( x -- )
    0 0 ED-SAY
    DUP ED-K-CLICK = IF                 // a click: the key it pressed, or done
        DROP ED-CLICK ?DUP 0= IF FALSE ED-ARMED? ! EXIT THEN
    THEN
    DUP K-F1 11 + <> IF FALSE ED-ARMED? ! THEN
    DUP K-F1 = IF DROP ED-TITLE? @ 0= ED-TITLE? ! EXIT THEN
    DUP K-F1 1 + = IF DROP ED-SAVE EXIT THEN
    DUP K-F1 2 + = IF DROP ED-RESTORE EXIT THEN
    DUP K-F1 3 + = IF DROP S" next block (0: none): " ED-BUF 36 + @ 36 ED-SET EXIT THEN
    DUP K-F1 4 + = IF DROP ED-INS-LINE EXIT THEN
    DUP K-F1 5 + = IF DROP ED-DEL-LINE EXIT THEN
    DUP K-F1 6 + = IF DROP ED-NEXT-TYPE EXIT THEN
    DUP K-F1 8 + = IF DROP ED-NEXT-LANG EXIT THEN
    DUP K-PRIOR = IF DROP ED-BACK EXIT THEN
    DUP K-NEXT = IF DROP ED-ON EXIT THEN
    DUP K-INSERT = IF DROP ED-INSERT? @ 0= ED-INSERT? ! EXIT THEN
    DUP K-F1 9 + = IF DROP ED-FLIP EXIT THEN
    DUP K-F1 10 + = IF DROP S" shadow block (0: none): " ED-SHADOW-U0 40 ED-SET EXIT THEN
    DUP K-F1 11 + = IF DROP ED-EXIT EXIT THEN
    ED-TITLE? @ IF ED-TITLE-KEY ELSE ED-TEXT-KEY THEN ;
// ED-LOOP ( -- ) draw, wait for a key or a click, do it; until F12
: ED-LOOP ( -- )
    FALSE ED-DONE? !  FALSE ED-ARMED? !
    BEGIN ED-DRAW ED-CURSOR ED-WAIT ED-KEY ED-DONE? @ UNTIL ;
FORTH-WORDLIST SET-CURRENT            // EDIT into FORTH, EDITOR still searched

// EDIT ( u -- ) edit source block u on the whole screen. F1 title / text, F2 write the
// block, F3 restore it from the card, F4 the next block (LOAD goes on with it), F5 F6
// insert / delete a line, F7 the block's type, F9 its language, Page Up / Page Down
// the block 2 before / after, Insert insert / overwrite, F10 go to the shadow block
// (from a shadow block: back to its source block), F11 set the shadow block, F12
// exit. A click of the mouse's left button puts the cursor on
// the character under the pointer (the text or the title); a click on a function key
// in the bottom row (or PgUp, Dn) is that key; the wheel moves the cursor 3 lines up or
// down. The screen and the mouse
// come back as they were. A directory block
// (FILE): -265, it is not changed.
: EDIT ( u -- )
    DUP BLOCK @ $900DF11E = IF -265 THROW THEN   // not there: the error now
    BASE @ >R DECIMAL                   // the numbers in decimal (BASE back after)
    ED-SCREEN SCREEN-SAVE
    TEXT 0 60 TEXT-WINDOW
    TRUE ED-INSERT? !  0 ED-OLDROW !  ED-MOUSE-ON
    ['] ED-LOAD CATCH ?DUP 0= IF ['] ED-LOOP CATCH THEN
    ED-MOUSE-OFF  ED-SCREEN SCREEN-RESTORE
    R> BASE !  THROW ;

// ================================================================ forgetting, WARM
SYSTEM-WORDLIST SET-CURRENT
// (QUIET) ( -- ) what a program can leave running, as COLD has it: the sound, timer 1 and
// the sprites off, 'KEY and 'EMIT, the keys' repeat and the break key
: (QUIET) ( -- )
    SND-STOP SOUND-OFF  T1-STOP
    SPRITES-OFF  0 SPRITE-IO !  COLLISIONS 2DROP
    ['] (KEY) OPERATOR 12 + !  ['] (EMIT) OPERATOR 16 + !
    500 KEY-DELAY !  33 KEY-RATE !  250 BREAK-MS ! ;
// (TRIM) ( a wid -- ) the word list without its words from address a on
: (TRIM) ( a wid -- )
    128 OVER + SWAP DO
        I @ BEGIN 2DUP SWAP U< 0= WHILE 4 - @ $7FFFF0 AND REPEAT I !
    4 +LOOP DROP ;
// (FORGET) ( a -- ) everything compiled from address a on forgotten, HERE is a again:
// the words (in all vocabularies), the vocabularies, the tasks (KILL), GUI-XT, the entries in
// SRC-LOG; the search order ONLY FORTH DEFINITIONS when it had one of them. What
// older words or the hardware know of it is the caller's to undo ((QUIET)); its memory in the
// FORTH heap stays taken. Only for OPERATOR
: (FORGET) ( a -- )
    OPERATOR LINK HIS @ BEGIN DUP OPERATOR <> WHILE       ( a task )
        DUP LINK HIS @ SWAP                          ( a next task )
        DUP TASK-NAME DROP 3 PICK HERE WITHIN IF KILL ELSE DROP THEN
    REPEAT DROP
    VOC-LINK @ BEGIN 2DUP SWAP U< 0= WHILE 32 CELLS + @ REPEAT VOC-LINK !
    DUP FORTH-WORDLIST (TRIM)  DUP COMPUTER-WORDLIST (TRIM)
    DUP SYSTEM-WORDLIST (TRIM)  DUP ROOT-WORDLIST (TRIM)
    VOC-LINK @ BEGIN DUP WHILE 2DUP (TRIM) 32 CELLS + @ REPEAT DROP
    CURRENT @ OVER HERE WITHIN
    #ORDER @ 0 ?DO CONTEXT I CELLS + @ 2 PICK HERE WITHIN OR LOOP
    IF ONLY FORTH DEFINITIONS THEN
    GUI-XT @ OVER HERE WITHIN IF 0 GUI-XT ! THEN
    BEGIN DUP SRC-LOG @ @ SWAP U< 0= WHILE -8 SRC-LOG +! REPEAT
    8 SRC-LOG +!  0 OVER SRC-LOG @ 2!                      // from a on no block
    0 $770114 !  0 $770120 !  0 $770138 !   // the peephole's record (PEEP)
    HERE - ALLOT ;
FORTH-WORDLIST SET-CURRENT
// WARM ( -- ) everything back in order, as COLD leaves it, but nothing defined is lost:
// the words, the variables, the FORTH heap, a loaded Scheme, the changed blocks in their
// buffers all stay. The other tasks HALTed (ACTIVATE starts them again), the facilities
// and the GUI's mark free, the sound, the sprites, the mouse and timer 1 off, the text
// on the whole screen, cleared, green on black, 'KEY and 'EMIT, the keys' repeat and the
// break key as at COLD, DECIMAL, ONLY FORTH DEFINITIONS; the stacks empty, QUIT. The palette, the
// fonts and the pixels stay as they are. Only for OPERATOR
: WARM ( -- )
    UP@ OPERATOR <> ABORT" WARM: only for OPERATOR"
    OPERATOR BEGIN LINK HIS @ DUP OPERATOR <> WHILE DUP HALT REPEAT DROP
    0 SCREEN !  0 SERIAL !  0 KEYS !  0 GUI-CODE !
    MOUSE-OFF  (QUIET)
    $76000000 COLOURS !  TEXT  0 60 TEXT-WINDOW CLS
    DECIMAL  ONLY FORTH DEFINITIONS
    ." flo32 FORTH, warm: " UNUSED U. ." bytes free" CR
    0 UP@ 32 - !  ABORT ;                 // no CATCH: the stacks empty, QUIT

ONLY FORTH DEFINITIONS

// At COLD: the clock from the real-time clock, when the DS3231 is there
RTC-LOAD
