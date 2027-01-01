; forth.s: the FORTH kernel of the flo32 computer. The boot loader (../computer/boot.s)
; loads it from the flash, the microSD card or the serial port into the SDRAM at 0 and
; starts it; after COLD the flo32 is a FORTH machine.
;
;   make            build/forth.img (flo32as, flo32ld with forth.cfg, flo32img)
;   make test       boot it on the whole computer in simulation and talk to it
;
; The design is in memory.md (the memory), dictionary.md (headers, compiling) and
; tasks.md (PAUSE); the numbers are in memmap.inc.
;
; ---------------------------------------------------------------- what it is
;   - subroutine threaded with inlining: a colon definition is flo32 code; it calls
;     other words (JSRS / JSR / JSRL, the shortest that reaches) and has the short
;     ones (the primitives: INL > 0 in their header) copied in. ; and EXIT make a
;     last call a jump (a tail call): JSRx + 1 is JMPx, with the same offset, so they
;     only set bit 0 of the call's opcode.
;   - a peephole (c_peep, c_cond): a literal right before + - AND OR XOR, a shift or
;     * (a power of 2) becomes one instruction (no DUP, nothing popped); a literal
;     before a comparison becomes CMPI2; a comparison right before IF, WHILE, UNTIL
;     branches on its flags (no flag made, nothing tested twice). A CONSTANT, a
;     VARIABLE, TRUE, BL ... compile as their literal (the shortest LIT).
;   - pops and pushes that cancel (p_pop, c_pair, 2026-12-20): a word that ends by
;     popping S from memory right before one that pushes S back (+ 5, ! R@, + DUP):
;     neither goes to memory. OVER +, DUP >R and R> DROP are one instruction.
;   - short colon words inlined too (c_short, INLINE-MAX, 2026-12-20): ; sets their INL
;     when they have no call, no jump and nothing on the return stack.
;   - every word's code starts at a 16-byte line; the header (name, then one cell)
;     sits right in front of it (dictionary.md).
;   - T and S are the top two of the parameter stack, R the top of the return stack.
;     The hardware checks both stacks (PSPL .. RSPH): an underflow or overflow is
;     THROW -4 / -3 / -6 / -5.
;   - KEY takes from one input queue that the serial port (vector 22) and the
;     keyboard (vector 26) fill; EMIT writes to the screen and into the serial port's
;     output queue, which the serial port's TX interrupt empties. KEY with nothing to
;     read puts the task to sleep (PAUSE): with no task awake the processor WAITs.
;   - tasks: OPERATOR (COLD), and more with TASK / TERMINAL (editor.fs), in the ring
;     that PAUSE goes round (tasks.md); PAUSE keeps the Lisp stack's registers too.
;   - the screen: after a reset it goes on below what the boot loader wrote (the
;     loader's row, r14); the word COLD clears it (CLS). It scrolls at the bottom.
;   - the SD card for FORTH: SD-READ, SD-WRITE (the card's 512-byte blocks), the
;     standard BLOCK words on blocks of 4 KB (BLOCK, BUFFER, UPDATE, FLUSH, LOAD,
;     THRU, LIST; 4 buffers); a source block (for LOAD, LIST) is a header of 64
;     bytes (the first word SRC_MAGIC, $900DF00D) and 56 lines of 72 characters,
;     made with NEW-SOURCE, its lines at LINE; what the card is (SD-INFO, SD-BLOCKS, BLOCKS, SD-CSD,
;     SD-CID) and FONT (a font from the card into the font RAM).
;   - QUIT asks for each line with "> " and ends it with " ok".
;   - text and graphics: two layers, the text cell's LAYER bits say per cell which shows
;     (T-ROW, G-COL, T-WINDOW, LAYER!, LAYER-XY!, LAYER-ALL, ...), T! a
;     character, P! P@ P-LINE P-HLINE P-VLINE the pixels, CLS, CLG.
;   - the mouse: the frame interrupt adds its movement to MOUSE-X / MOUSE-Y (kept on
;     the screen), its buttons and wheel, and puts sprite 0 (the pointer) there; the
;     words (MOUSE-ON, MOUSE@, SPRITE, ...) are in editor.fs.
;   - words written in FORTH: wordlists.fs, asm.fs and editor.fs, in the image as text
;     (fs_text), compiled by COLD (EVALUATE) in that order before the banner: the word
;     lists (VOCABULARY, ALSO, ORDER, ...), the assembler (the vocabulary ASSEMBLER:
;     CODE ... END-CODE, [ASM ... ASM]), EKEY (a key, the escape sequences of the
;     function keys and the arrows made one) and the block editor EDIT.
;   - the system's source blocks: COLD LOADs the first block of the range SYSTEM (a
;     source block) before the startup block: the vocabulary FILE, the directories
;     (source/file.fb: DIR, CD, MKDIR, ADD-FILE, ...; directory blocks, DIR_MAGIC, in
;     the range DIR at the start of DATA; the kernel writes and checks their CRC as a
;     source block's).
;
; ---------------------------------------------------------------- the registers
;   T, S, R     the stacks' tops
;   r0 .. r29   scratch: free in every word, and not kept across a call (a device's
;               handler saves what it uses on the interrupts' stack)
;   r13         LDA's (below) own scratch: a device's handler with an LDA saves it too
;   r30 = GP    the globals + $80 (G_...)        r31 = UP  the running task + $80 (U_...)
;
; ---------------------------------------------------------------- the vector table
;   0       reset: COLD (INTR 0 starts FORTH again)
;   1       an undefined opcode: THROW -256
;   4       CONS: the heap is full: THROW -257 (no garbage collector yet)
;   8 .. 11 a stack's limit: THROW -3 (PSP overflow), -4, -5 (RSP), -6
;   12, 13  the Lisp stack's limit (LSP: LPUSH, LPOP): THROW -276 (overflow), -277
;   17      the display's frame: counts FRAMES, the clock (only its jiffies when
;           CLOCK-RTC is set: vector 31 then counts the seconds); follows the mouse
;   19      timer 0: MILLIS, the keyboard's auto-repeat
;   22      the serial port: received bytes into the input queue; the output queue
;           to the transmitter
;   24      the second serial port: received bytes into its own queue (S1Q), for
;           UART1-KEY (editor.fs); it sends without interrupts (UART1-EMIT)
;   26      the keyboard: key codes to characters (US layout), into the input queue
;   31      the real-time clock: the DS3231's SQW fell; with CLOCK-RTC set, the
;           clock's second
;   others  THROW -258 (unexpected interrupt or exception)

        .include "memmap.inc"

; ---------------------------------------------------------------- macros
; A word's header: the padding, the name, the header cell, then the code at xt (a
; 16-byte boundary). prev is the word before it in its thread, len the name's length: both are
; filled in and checked by tools/heads.py (make runs it).
.macro HEAD hxt, hprev, hname, hlen, hflags, hinl
        .align  16
        .res    (12 - hlen) & 15
        .ascii  hname
        .word   hprev + (hlen << H_LEN_SHIFT) + (hinl << H_INL_SHIFT) + hflags
hxt:
.endmacro

; a user variable: ( -- addr ), inlined
.macro USERV hxt, hprev, hname, hlen, hoff
        HEAD    hxt, hprev, hname, hlen, 0, 7
        DUP
        MOV2    T, r31
        ADDI2   T, hoff
        RET
.endmacro

; a global variable: ( -- addr ), inlined
.macro GLOBV hxt, hprev, hname, hlen, hoff
        HEAD    hxt, hprev, hname, hlen, 0, 7
        DUP
        MOV2    T, r30
        ADDI2   T, hoff
        RET
.endmacro

; push a constant: ( -- v )
.macro PUSHL pv
        DUP
        LIT     pv
.endmacro

; a constant (an address) into a register, T kept (r13 is the scratch)
.macro LDA lreg, lv
        MOV2    r13, T
        LIT     lv
        MOVR    lreg, T
        MOV2    T, r13
.endmacro

; a device's handler: a register kept on the interrupts' parameter stack (I = 1: PSP is
; iPSP), and put back; T and S come back as they were
.macro ISAVE ireg
        DUP
        MOVR    T, ireg
.endmacro
.macro IREST ireg
        MOVR    ireg, T
        DROP
.endmacro

; print the string that follows (in the code, ending with a 0)
.macro ZDOTQ zs
        CALL    zdotq
        .asciiz zs
.endmacro

; r0 / r2 (32 bits, unsigned, r2 not 0): T = the remainder, TMPL = the quotient, S = r2;
; the flags change. A tick a step (/MOD, /, MOD; udiv has its own, with a high word).
.macro DIV33
        MOV2    TMPL, r0
        MOV2    S, r2
        MOVI2   T, 0
        MOVI2   ST, 0                   ; C = 0
        .rept   33
        DIVS
        .endr
        RORC                            ; {C, T} >> 1
.endmacro

F_IC        = F_IMMEDIATE + F_COMPILE
KBD_KEYS    = $39               ; the keyboard's table: key codes 0 .. $38
OP_SKIP     = $3C               ; SKIP: the compiler's padding to the next line

        .import __BSS_END__

        .code
; ================================================================ the vector table
reset:  B       A, cold                 ; 0  reset
        .align  4
        B       A, exc_undef            ; 1  an undefined opcode
        .align  4
        .rept   2
        B       A, exc_other            ; 2, 3
        .align  4
        .endr
        B       A, exc_heap             ; 4  CONS: the heap is full
        .align  4
        .rept   3
        B       A, exc_other            ; 5 .. 7
        .align  4
        .endr
        B       A, exc_povf             ; 8  PSP overflow
        .align  4
        B       A, exc_punf             ; 9  PSP underflow
        .align  4
        B       A, exc_rovf             ; 10 RSP overflow
        .align  4
        B       A, exc_runf             ; 11 RSP underflow
        .align  4
        B       A, exc_lovf             ; 12 LSP overflow (LPUSH)
        .align  4
        B       A, exc_lunf             ; 13 LSP underflow (LPOP)
        .align  4
        .rept   2
        B       A, exc_other            ; 14, 15
        .align  4
        .endr
        B       A, irq_other            ; 16 the display's line interrupt (off)
        .align  4
        B       A, irq_frame            ; 17 the display's frame interrupt
        .align  4
        B       A, irq_sound            ; 18 the sound: the banks (SND-START)
        .align  4
        B       A, irq_timer0           ; 19 timer 0: every millisecond
        .align  4
        B       A, irq_other            ; 20 Ethernet (off: polled)
        .align  4
        B       A, irq_other            ; 21 (no device)
        .align  4
        B       A, irq_serial           ; 22 the serial port
        .align  4
        B       A, irq_other            ; 23 interrupt input 0 (off: polled, EXT?)
        .align  4
        B       A, irq_uart1            ; 24 the second serial port
        .align  4
        B       A, irq_other            ; 25 interrupt input 1 (off)
        .align  4
        B       A, irq_kbd              ; 26 the keyboard and the mouse
        .align  4
        B       A, irq_other            ; 27 interrupt input 2 (off)
        .align  4
        B       A, irq_other            ; 28 timer 1 (off: polled, T1?)
        .align  4
        B       A, irq_other            ; 29 interrupt input 3 (off)
        .align  4
        B       A, irq_other            ; 30 the buttons (off)
        .align  4
        B       A, irq_rtc              ; 31 the real-time clock: SQW fell
        .align  4
        .rept   224
        B       A, exc_other            ; 32 .. 255
        .align  4
        .endr

; ================================================================ the interrupts
; A device's interrupt runs its handler on the interrupts' stacks (I = 1: PSP and RSP
; are iPSP and iRSP, set by COLD), so a task's stacks are never touched. No register is
; kept for the handlers: each keeps the flags with PUSHF / POPF and the registers it
; uses with ISAVE / IREST (on its own parameter stack), uses GP for the globals, and
; ends with EOI and RTI. T and S are the program's: what a handler pushes it pops.

; ---------------------------------------------------------------- 17: the frame
; FRAMES + 1, the clock; then the mouse, while it is followed (D_MOUSE: mouse_frame).
; The clock's second: VSYNC-RATE jiffies; or, with CLOCK-RTC (G_RTC: the I2C bus,
; ../rtc/i2c.v), the real-time clock's interrupt (vector 31, irq_rtc) at each fall of
; the DS3231's SQW: CLOCK-JIFFY then counts on to VSYNC-RATE - 1 and waits there for it.
irq_frame:
        PUSHF
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDR3    r24, r30, G_FRAMES      ; FRAMES (JIFFIES) + 1
        INCR    r24
        STR3    r24, r30, G_FRAMES
        LDR3    r24, r30, G_JIFFY       ; the clock: VSYNC-RATE jiffies make a second
        INCR    r24
        LDR3    r25, r30, G_VRATE
        CMP2    r24, r25
        B       LO, @jif
        LDR3    r26, r30, G_RTC         ; the seconds from the real-time clock?
        CMPI2   r26, 0
        B       NE, @ack                ; yes: wait at VSYNC-RATE - 1 for its interrupt
        CALL    clock_second
        B       A, @ack
@jif:   STR3    r24, r30, G_JIFFY
@ack:   LDR3    r24, r30, G_DRV         ; the mouse followed?
        LDR3    r25, r24, D_MOUSE
        CMPI2   r25, 0
        B       EQ, @still
        CALL    mouse_frame
@still: LDR3    r24, r30, G_VIDEO
        MOVI2   r25, 2
        STR3    r25, r24, $30           ; IRQ_STATUS: FRAME cleared
        LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r25
        IREST   r24
        POPF
        RTI

; clock_second: a second of the clock: CLOCK-JIFFY 0, CLOCK + 1, 0 again at midnight,
; and then DAYS + 1 (the next date). From the handlers (irq_frame, irq_rtc); uses r24,
; r25.
clock_second:
        MOVI2   r24, 0                  ; CLOCK-JIFFY 0
        STR3    r24, r30, G_JIFFY
        LDR3    r24, r30, G_CLOCK       ; CLOCK + 1: 0 again at midnight
        INCR    r24
        LDR3    r25, r30, G_DAY
        CMP2    r24, r25
        B       LO, @sec
        LDR3    r24, r30, G_DAYS        ; midnight: DAYS + 1, the next date
        INCR    r24
        STR3    r24, r30, G_DAYS
        MOVI2   r24, 0
@sec:   STR3    r24, r30, G_CLOCK
        RET

; ---------------------------------------------------------------- 31: the real-time clock
; The DS3231's SQW fell (../rtc/i2c.v: STATUS.SECF with CTRL.SECIE, line 15): its next
; second. With CLOCK-RTC set it is the clock's second (clock_second); without, it is
; only taken. SECF cleared, EOI. (RTC-LOAD keeps SECIE 0 while it waits for SECF.)
irq_rtc:
        PUSHF
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        LDR3    r26, r30, G_I2C         ; STATUS: SECF cleared
        MOVI2   r24, 1
        STR3    r24, r26, 4
        LDR3    r24, r30, G_RTC         ; the clock's seconds from the real-time clock?
        CMPI2   r24, 0
        B       EQ, @ack
        CALL    clock_second
@ack:   LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r26
        IREST   r25
        IREST   r24
        POPF
        RTI

; mouse_frame: the mouse, once a frame (r24 DRIVERS, r25 D_MOUSE). MOUSE (the sums of
; dx and dy since the last read) is added to MOUSE-X and MOUSE-Y, which stay on the
; screen (0 .. D_XMAX, 0 .. D_YMAX); BUTTONS gives the buttons now (D_MBTN) and the
; wheel's clicks (summed in D_MWHEEL); a button that went down counts one more in
; D_CLICKS (a cell each: the program only reads them, so nothing is lost between
; the handler and the program). With bit 1 of D_MOUSE, sprite 0's POS = MOUSE-X/Y
; less the hot spot: the sprite table is copied in line 522, so the pointer moves in
; the frame that follows. Uses r25 .. r29.
mouse_frame:
        LDR3    r26, r30, G_KBD
        LDR3    r27, r26, 12            ; MOUSE: dy 31..16, dx 15..0 (reading takes them)
        MOVI2   r29, 16
        LSL3    r26, r27, r29
        ASR2    r26, r29                ; dx, signed
        ASR2    r27, r29                ; dy, signed
        LDR3    r28, r24, D_MX          ; MOUSE-X + dx, 0 .. XMAX
        ADD2    r28, r26
        MOVI2   r29, 0
        MAX2    r28, r29
        LDR3    r29, r24, D_XMAX
        MIN2    r28, r29
        STR3    r28, r24, D_MX
        LDR3    r28, r24, D_MY          ; MOUSE-Y + dy, 0 .. YMAX
        ADD2    r28, r27
        MOVI2   r29, 0
        MAX2    r28, r29
        LDR3    r29, r24, D_YMAX
        MIN2    r28, r29
        STR3    r28, r24, D_MY
        LDR3    r26, r30, G_KBD
        LDR3    r28, r26, 16            ; BUTTONS: wheel 15..8, buttons 7..0 (takes the wheel)
        MOVI2   r29, 16
        LSL3    r26, r28, r29
        MOVI2   r29, 24
        ASR2    r26, r29                ; the wheel's clicks, signed
        LDR3    r27, r24, D_MWHEEL
        ADD2    r27, r26
        STR3    r27, r24, D_MWHEEL
        LSL2    r28, r29                ; the buttons now: bits 7..0 (r29 = 24)
        LSR2    r28, r29
        LDR3    r27, r24, D_MBTN        ; the buttons before
        STR3    r28, r24, D_MBTN
        MOVI2   r26, -1
        XOR2    r27, r26
        AND2    r27, r28                ; the buttons that went down
        MOVI2   r29, 1
        MOV2    r26, r27                ; the left one: D_CLICKS + 1
        AND2    r26, r29
        LDR3    r28, r24, D_CLICKS
        ADD2    r28, r26
        STR3    r28, r24, D_CLICKS
        LSR2    r27, r29                ; the right one
        MOV2    r26, r27
        AND2    r26, r29
        LDR3    r28, r24, D_CLICKS + 4
        ADD2    r28, r26
        STR3    r28, r24, D_CLICKS + 4
        LSR2    r27, r29                ; the middle one
        AND2    r27, r29
        LDR3    r28, r24, D_CLICKS + 8
        ADD2    r28, r27
        STR3    r28, r24, D_CLICKS + 8
        MOVI2   r29, 2                  ; the pointer?
        AND2    r25, r29
        B       EQ, @ret
        LDR3    r26, r24, D_MX          ; X = MOUSE-X - HOTX: bits 10..0
        LDR3    r29, r24, D_HOTX
        SUB2    r26, r29
        MOVI2   r29, 21
        LSL2    r26, r29
        LSR2    r26, r29
        LDR3    r27, r24, D_MY          ; Y = MOUSE-Y - HOTY: bits 26..16
        LDR3    r28, r24, D_HOTY
        SUB2    r27, r28
        LSL2    r27, r29
        MOVI2   r29, 5
        LSR2    r27, r29
        OR2     r26, r27
        LDR3    r27, r30, G_VIDEO       ; sprite 0's POS: the video registers + $800
        MOVI2   r28, 1
        MOVI2   r29, 11
        LSL2    r28, r29
        ADD2    r27, r28
        STR     r26, r27
@ret:   RET

; ---------------------------------------------------------------- 22: timer 0
; Every millisecond (COLD: T0PERIOD = FREQ / 1000): MILLIS + 1. Then the tasks asleep
; in MS: round the ring from the running task (r31 is always a task of the ring, in
; PAUSE's scan too), each U_MS that is not 0 counts down, and at 0 its task wakes. Then the
; keyboard's auto-repeat: while a key is held (D_RKEY, set by irq_kbd), D_RCNT counts
; down; at the end the key is pressed once more (kbd_repeat) and D_RCNT starts again
; from KEY-RATE.
irq_timer0:
        PUSHF
        ISAVE   r24
        ISAVE   r25
        LDR3    r24, r30, G_TICKS       ; MILLIS + 1
        INCR    r24
        STR3    r24, r30, G_TICKS
        MOV2    r25, r31                ; the tasks in MS
@task:  LDR3    r24, r25, U_MS
        CMPI2   r24, 0
        B       EQ, @next
        ADDI2   r24, -1
        STR3    r24, r25, U_MS          ; (no flags)
        B       NE, @next
        MOVI2   r24, 1                  ; its time is up: awake
        STR3    r24, r25, U_STATUS
@next:  LDR3    r25, r25, U_LINK
        CMP2    r25, r31
        B       NE, @task
        LDR3    r24, r30, G_DRV         ; a key held down?
        LDR3    r25, r24, D_RKEY
        CMPI2   r25, 0
        B       EQ, @ack
        LDR3    r25, r24, D_RCNT
        CMPI2   r25, 1
        B       LE, @fire
        ADDI2   r25, -1
        STR3    r25, r24, D_RCNT
        B       A, @ack
@fire:  LDR3    r25, r24, D_RRATE       ; the next one after KEY-RATE ms
        STR3    r25, r24, D_RCNT
        CALL    kbd_repeat
@ack:   LDR3    r24, r30, G_TIMER
        LDR3    r25, r30, G_T0ACK
        STR3    r25, r24, 0             ; T0CTRL: F, OVR cleared (EN, IE kept)
        LDR3    r24, r30, G_BRKT        ; a Ctrl-C that no KEY has taken?
        CMPI2   r24, 0
        B       NE, @brk
@eoi:   LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r25
        IREST   r24
        POPF
        RTI

; The break key. inq_put sees a Ctrl-C and starts G_BRKT (BREAK-MS). A program that
; reads its keys takes it within that time: then it is a key like any other ((KEY) sets
; G_BRKT back to 0). Else, here: THROW -28 in the task that has not come to PAUSE since
; (it keeps all the others waiting), or, when the tasks take their turns, in OPERATOR:
; at once if it runs, else when PAUSE goes on with it. A task with BREAK-OFF first
; comes to its BREAK-ON: asked again every millisecond.
@brk:   ADDI2   r24, -1
        B       EQ, @now
        STR3    r24, r30, G_BRKT
        B       A, @eoi
@now:   LDR3    r25, r30, G_BRKTO       ; decided already which task?
        CMPI2   r25, 0
        B       NE, @have
        LDR3    r24, r30, G_DRV         ; what was typed before the Ctrl-C, and the
        STR3    r25, r24, D_RKEY        ; Ctrl-C: gone (and it repeats no more)
        LDR3    r25, r24, D_BRKPOS
        STR3    r25, r30, G_INTAIL
        MOV2    r25, r31
        LDR3    r24, r30, G_PSTATE
        CMPI2   r24, 0
        B       EQ, @set
        MOVI2   r25, (OP_UP - GP_BASE) >> 8     ; OPERATOR (no LDA here: it needs r13)
        MOVI2   r24, 8
        LSL2    r25, r24
        ADD2    r25, r30
@set:   STR3    r25, r30, G_BRKTO
@have:  LDR3    r24, r25, U_NOBRK
        CMPI2   r24, 0
        B       NE, @eoi
        STR3    r24, r25, U_MS          ; awake, whatever it waits for
        MOVI2   r24, 1
        STR3    r24, r25, U_STATUS
        CMP2    r25, r31
        B       NE, @eoi
        LDR3    r24, r30, G_PSTATE      ; in PAUSE: PAUSE does it (w_pause)
        CMPI2   r24, 1
        B       EQ, @eoi
; brk_throw: the break happens in the running task (r0, r1 are free)
brk_throw:
        MOVI2   r0, 0
        STR3    r0, r30, G_BRKT
        STR3    r0, r30, G_BRKTO
        MOVI2   r0, -28
        B       A, throw_r0

; kbd_repeat: the held key D_RKEY once more, with the modifiers held now (D_RMOD),
; through kbd_press. Only while the input queue is empty: a program that is slow to
; read does not find a pile of repeats after the key is let go. A device plugged in
; or out (GONE in STATUS: the keyboard may be gone with the key down) ends the
; repeat; GONE is cleared. r24 DRIVERS; keeps every register but r25.
kbd_repeat:
        ISAVE   r1
        ISAVE   r4
        ISAVE   r5
        ISAVE   r6
        ISAVE   r7
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDR3    r25, r30, G_KBD
        LDR     r26, r25                ; STATUS: GONE?
        MOVI2   r27, $10
        AND2    r26, r27
        B       EQ, @here
        STR     r27, r25                ; GONE cleared
        MOVI2   r26, 0
        STR3    r26, r24, D_RKEY        ; no more repeats
        B       A, @ret
@here:  LDR3    r26, r30, G_INHEAD      ; the queue empty?
        LDR3    r27, r30, G_INTAIL
        CMP2    r26, r27
        B       NE, @ret
        LDR3    r5, r24, D_RKEY
        LDR3    r1, r24, D_RMOD
        CALL    kbd_press
@ret:   IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r7
        IREST   r6
        IREST   r5
        IREST   r4
        IREST   r1
        RET

; ---------------------------------------------------------------- 22: the serial port
; RX: every byte that came, into the input queue. TX (while TXIE is on): bytes from
; the output queue into the transmitter until it is full; with the queue empty, TXIE
; off. The tasks waiting in KEY / EMIT are woken.
irq_serial:
        PUSHF
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDR3    r24, r30, G_UART
@rx:    LDR     r25, r24                ; DATA: bit 8 = a byte came
        MOVI2   r27, 8
        LSR3    r26, r25, r27
        B       EQ, @tx
        MOV2    r29, r25
        CALL    inq_put
        B       A, @rx
@tx:    LDR3    r25, r24, 12            ; CTRL: TXIE on?
        MOVI2   r26, 2
        AND2    r26, r25
        B       EQ, @done
@txl:   LDR3    r25, r24, 4             ; STATUS: TXF, the transmitter full?
        MOVI2   r26, 2
        AND2    r26, r25
        B       NE, @done
        LDR3    r26, r30, G_OUTTAIL
        LDR3    r27, r30, G_OUTHEAD
        CMP2    r26, r27
        B       EQ, @empty
        LDR3    r27, r30, G_OUTQB
        ADD2    r27, r26
        LDRB    r28, r27
        STR     r28, r24                ; DATA: send it
        INCR    r26
        LDR3    r27, r30, G_QMASK
        AND2    r26, r27
        STR3    r26, r30, G_OUTTAIL
        LDR3    r28, r30, G_OUTWAIT     ; a task waits for room?
        CMPI2   r28, 0
        B       EQ, @txl
        MOVI2   r29, 1
        STR3    r29, r28, U_STATUS      ; awake
        MOVI2   r29, 0
        STR3    r29, r30, G_OUTWAIT
        B       A, @txl
@empty: MOVI2   r25, 1                  ; CTRL = RXIE: no more TX interrupts
        STR3    r25, r24, 12
@done:  LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r25
        IREST   r24
        POPF
        RTI

; ---------------------------------------------------------------- 24: the second serial port
; Every byte that came, into its own queue (S1Q; its state S1VARS, S1_...); with the
; queue full it is lost and UART1-LOST counts it. Only RX interrupts (UART1-OPEN sets
; RXIE): UART1-EMIT sends without them. UART1-KEY takes from the queue.
irq_uart1:
        PUSHF
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDR3    r29, r30, G_DRV
        LDR3    r29, r29, D_S1          ; S1VARS
        LDR3    r24, r29, S1_IO
@rx:    LDR     r25, r24                ; DATA: bit 8 = a byte came
        MOVI2   r27, 8
        LSR3    r26, r25, r27
        B       EQ, @done
        LDR3    r26, r29, S1_HEAD
        MOV2    r27, r26
        INCR    r27
        LDR3    r28, r30, G_QMASK       ; 1023: S1Q is as big as INQ
        AND2    r27, r28
        LDR3    r28, r29, S1_TAIL
        CMP2    r27, r28
        B       EQ, @full
        LDR3    r28, r29, S1_QB
        ADD2    r28, r26
        STRB    r25, r28                ; the byte (bits 7..0)
        STR3    r27, r29, S1_HEAD
        B       A, @rx
@full:  LDR3    r28, r29, S1_LOST      ; full: lost, and counted
        INCR    r28
        STR3    r28, r29, S1_LOST
        B       A, @rx
@done:  LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r25
        IREST   r24
        POPF
        RTI

; ---------------------------------------------------------------- 18: the sound's banks
; The sample memory's two banks refilled from a ring of stereo samples in RAM (SNDVARS,
; SND_...; SND-START in editor.fs sets it up, SND-PUT fills it). For each bank that has
; been played (BSTATUS.DONE0, DONE1): BLEN samples from the ring into it (silence when
; the ring is empty, counted in SND_UNDER), READY, its DONE cleared. Stereo: a sample
; is a word, the bank at SAMPLE-RAM + $800 * bank.
irq_sound:
        PUSHF
        ISAVE   r13                     ; (LDA's scratch; and that of n + in a program)
        ISAVE   r20
        ISAVE   r21
        ISAVE   r22
        ISAVE   r23
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDA     r24, $FFFF0300          ; the sound
        LDA     r29, SNDVARS
        LDR3    r25, r24, 24            ; BSTATUS
        MOVI2   r26, 32                 ; DONE0
        AND3    r27, r25, r26
        CMPI2   r27, 0
        B       EQ, @b1
        MOVI2   r28, 0
        CALL    snd_fill
@b1:    LDR3    r25, r24, 24
        MOVI2   r26, 64                 ; DONE1
        AND3    r27, r25, r26
        CMPI2   r27, 0
        B       EQ, @done
        MOVI2   r28, 1
        CALL    snd_fill
@done:  LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r25
        IREST   r24
        IREST   r23
        IREST   r22
        IREST   r21
        IREST   r20
        IREST   r13
        POPF
        RTI

; snd_fill: bank r28 (0, 1) from the ring; r24 the sound, r29 SNDVARS. Uses r20 .. r23,
; r25 .. r27.
snd_fill:
        LDA     r20, $FFFF2000          ; SAMPLE-RAM
        MOVI2   r21, 11
        LSL3    r22, r28, r21           ; + $800 * bank
        ADD2    r20, r22                ; r20: where the next sample goes
        LDR3    r21, r24, 28            ; BLEN: the samples to write
        LDR3    r22, r29, SND_BUF
        LDR3    r23, r29, SND_TAIL      ; r23: the ring's next sample (a byte offset)
        LDR3    r25, r29, SND_HEAD
        LDR3    r26, r29, SND_MASK
@w:     CMP2    r23, r25                ; empty?
        B       EQ, @z
        ADD3    r27, r22, r23
        LDR     r27, r27                ; the sample: right 31..16, left 15..0
        STR     r27, r20
        ADDI2   r23, 4
        AND2    r23, r26
        B       A, @n
@z:     MOVI2   r27, 0                  ; silence, counted
        STR     r27, r20
        LDR3    r27, r29, SND_UNDER
        INCR    r27
        STR3    r27, r29, SND_UNDER
@n:     INCWR   r20
        DECR    r21
        B       NE, @w
        STR3    r23, r29, SND_TAIL
        MOVI2   r27, 1
        LSL2    r27, r28
        STR3    r27, r24, 32            ; READY: the bank is full
        MOVI2   r27, 32
        LSL2    r27, r28
        STR3    r27, r24, 24            ; BSTATUS: its DONE cleared
        RET

; inq_put: the byte in r29 into the input queue (lost if it is full), a Ctrl-C starts
; the break key's time (irq_timer0), and the task
; waiting in KEY woken. Uses r26 .. r29.
inq_put:
        LDR3    r26, r30, G_INHEAD
        MOV2    r27, r26
        INCR    r27
        LDR3    r28, r30, G_QMASK
        AND2    r27, r28
        LDR3    r28, r30, G_INTAIL
        CMP2    r27, r28
        B       EQ, @full
        LDR3    r28, r30, G_INQB
        ADD2    r28, r26
        STRB    r29, r28
        STR3    r27, r30, G_INHEAD
        B       A, @brk
@full:  MOV2    r27, r26                ; lost; but a Ctrl-C still counts
@brk:   MOVI2   r26, 24                 ; Ctrl-C (bits 7..0 = 3)?
        LSL3    r28, r29, r26
        LSR2    r28, r26
        CMPI2   r28, 3
        B       NE, @wake
        LDR3    r28, r30, G_BRKT        ; it counts down already?
        CMPI2   r28, 1
        B       GT, @pos
        LDR3    r28, r30, G_BRKMS       ; the break key: irq_timer0
        STR3    r28, r30, G_BRKT
        MOVI2   r28, 0
        STR3    r28, r30, G_BRKTO
        LDR3    r28, r30, G_PSTATE      ; running: no PAUSE since now
        CMPI2   r28, 1
        B       EQ, @pos
        MOVI2   r28, 0
        STR3    r28, r30, G_PSTATE
@pos:   LDR3    r28, r30, G_DRV
        STR3    r27, r28, D_BRKPOS
@wake:  LDR3    r28, r30, G_INWAIT
        CMPI2   r28, 0
        B       EQ, @ret
        MOVI2   r29, 1
        STR3    r29, r28, U_STATUS      ; awake
        MOVI2   r29, 0
        STR3    r29, r30, G_INWAIT
@ret:   RET

; ---------------------------------------------------------------- 20: the keyboard
; Each report (KEYS0, KEYS1: the modifiers and six key codes) is compared with the one
; before: a key code that is new is a key just pressed. It becomes a character (the
; US layout, kbd_table), with Shift, Caps Lock and Ctrl. Num Lock, Caps Lock and
; Scroll Lock flip their bit in D_LOCKS and light their LED on the keyboard (LEDS).
; F1 .. F12, the arrows, Insert, Delete, Home, End, Page Up and Page Down become the
; escape sequences an xterm sends (kbd_special: ESC [ A, ESC O P, ESC [ 15 ~, ...), so
; the keyboard and a terminal on the serial port give the same bytes; EKEY reads them
; as one key, ACCEPT leaves them out. The numeric keypad: / * - + Enter always their
; character; 0 .. 9 and . the digits with Num Lock on, else (or with Shift, the other
; way) the keys of the middle block (Insert, End, Down, ...: kbd_kpnav). The ISO key
; left of Z ($64): backslash and |.
; Auto-repeat: the last key pressed (not a lock key) is kept in D_RKEY until a report
; no longer holds it; timer 0's handler presses it again after KEY-DELAY ms, then every
; KEY-RATE ms (kbd_repeat). D_RMOD follows the modifiers of every report.
; The handler uses r0 .. r7 and r24 .. r29: all kept on the interrupts' stack.
irq_kbd:
        PUSHF
        ISAVE   r0
        ISAVE   r1
        ISAVE   r2
        ISAVE   r3
        ISAVE   r4
        ISAVE   r5
        ISAVE   r6
        ISAVE   r7
        ISAVE   r24
        ISAVE   r25
        ISAVE   r26
        ISAVE   r27
        ISAVE   r28
        ISAVE   r29
        LDR3    r24, r30, G_DRV
@next:  LDR3    r25, r30, G_KBD
        LDR     r0, r25                 ; STATUS: KEY, a report waits?
        MOVI2   r1, 1
        AND2    r1, r0
        B       EQ, @done
        LDR3    r1, r25, 4              ; KEYS0: modifiers, -, key 1, key 2
        LDR3    r2, r25, 8              ; KEYS1: keys 3 .. 6 (takes the report)
        STR3    r1, r24, D_NEW
        STR3    r2, r24, D_NEW + 4
        STR3    r1, r24, D_RMOD         ; the repeat takes the modifiers held now
        LDR3    r5, r24, D_RKEY         ; the key repeating: still down?
        CMPI2   r5, 0
        B       EQ, @keys
        MOVI2   r6, 2
@held:  ADD3    r4, r24, r6
        LDRB3   r7, r4, D_NEW
        CMP2    r7, r5
        B       EQ, @keys
        INCR    r6
        CMPI2   r6, 8
        B       LO, @held
        MOVI2   r5, 0                   ; let go: no more repeats
        STR3    r5, r24, D_RKEY
@keys:  MOVI2   r3, 2                   ; byte 2 .. 7: the key codes
@key:   ADD3    r4, r24, r3
        LDRB3   r5, r4, D_NEW
        CMPI2   r5, 4
        B       LO, @nextk              ; 0 none, 1 too many keys, 2, 3 errors
        MOVI2   r6, 2                   ; down already in the last report?
@old:   ADD3    r4, r24, r6
        LDRB3   r7, r4, D_PREV
        CMP2    r7, r5
        B       EQ, @nextk
        INCR    r6
        CMPI2   r6, 8
        B       LO, @old
        CALL    kbd_press               ; new: pressed now (r5 kept)
        CMPI2   r5, $39                 ; the lock keys do not repeat: Caps Lock,
        B       EQ, @nextk
        CMPI2   r5, $47                 ; Scroll Lock,
        B       EQ, @nextk
        CMPI2   r5, $53                 ; Num Lock
        B       EQ, @nextk
        LDR3    r4, r24, D_RDELAY       ; KEY-DELAY 0: no repeat
        CMPI2   r4, 0
        B       EQ, @nextk
        STR3    r5, r24, D_RKEY         ; the last key pressed repeats
        STR3    r4, r24, D_RCNT         ; after KEY-DELAY ms
@nextk: INCR    r3
        CMPI2   r3, 8
        B       LO, @key
        LDR3    r4, r24, D_NEW          ; this report is the last one now
        STR3    r4, r24, D_PREV
        LDR3    r4, r24, D_NEW + 4
        STR3    r4, r24, D_PREV + 4
        B       A, @next
@done:  LDR3    r24, r30, G_IRQC
        STR3    r24, r24, 12            ; EOI
        IREST   r29
        IREST   r28
        IREST   r27
        IREST   r26
        IREST   r25
        IREST   r24
        IREST   r7
        IREST   r6
        IREST   r5
        IREST   r4
        IREST   r3
        IREST   r2
        IREST   r1
        IREST   r0
        POPF
        RTI

; kbd_press: key code r5 pressed, the modifiers in r1 (bits 7..0: bit 0 left Ctrl, 1
; left Shift, 4 right Ctrl, 5 right Shift). r24 DRIVERS, r25 the keyboard. Uses r4,
; r6, r7, r26 .. r29.
kbd_press:
        MOVI2   r6, 2                   ; Caps Lock: bit 1 of D_LOCKS and LEDS
        CMPI2   r5, $39
        B       EQ, @lock
        MOVI2   r6, 1                   ; Num Lock: bit 0
        CMPI2   r5, $53
        B       EQ, @lock
        MOVI2   r6, 4                   ; Scroll Lock: bit 2
        CMPI2   r5, $47
        B       NE, @char
@lock:  LDR3    r4, r24, D_LOCKS        ; flipped, and the LEDs as D_LOCKS
        XOR2    r4, r6
        STR3    r4, r24, D_LOCKS
        STR3    r4, r25, 20             ; LEDS
        RET
@char:  CMPI2   r5, KBD_KEYS - 1
        B       HI, @spec               ; no character: a function key?
        LDR3    r4, r30, G_KTAB
        MOVI2   r6, $22                 ; Shift: the second table
        AND2    r6, r1
        B       EQ, @plain
        ADDI2   r4, KBD_KEYS
@plain: ADD2    r4, r5
        LDRB    r7, r4
        CMPI2   r7, 0
        B       EQ, @ret
        LDR3    r4, r24, D_LOCKS        ; Caps Lock: the letters the other way
        MOVI2   r6, 2
        AND2    r4, r6
        B       EQ, @ctrl
        CMPI2   r5, $04
        B       LO, @ctrl
        CMPI2   r5, $1D
        B       HI, @ctrl
        MOVI2   r6, $20
        XOR2    r7, r6
@ctrl:  MOVI2   r6, $11                 ; Ctrl: a control code
        AND2    r6, r1
        B       EQ, @put
        MOVI2   r6, $1F
        AND2    r7, r6
@put:   MOV2    r29, r7
        B       A, inq_put
@spec:  MOV2    r26, r5                 ; the key whose sequence goes in
        CMPI2   r5, $54
        B       HS, @kpad               ; the keypad, the ISO key
@seq:   CMPI2   r26, KSPEC_FIRST        ; F1 .. Up: ESC and its sequence
        B       LO, @ret
        CMPI2   r26, KSPEC_LAST
        B       HI, @ret
        LDR3    r4, r30, G_KSPEC
        MOV2    r6, r26
        ADDI2   r6, -KSPEC_FIRST
        ADD2    r6, r6
        ADD2    r6, r6
        ADD2    r4, r6                  ; its 4 bytes
        LDRB    r7, r4
        CMPI2   r7, 0
        B       EQ, @ret                ; none (Print Screen, Scroll Lock, Pause)
        MOVI2   r29, 27
        CALL    inq_put
        MOVI2   r6, 3
@sq:    LDRB    r29, r4
        CMPI2   r29, 0
        B       EQ, @ret
        CALL    inq_put
        INCR    r4
        NEXT    r6, @sq
@ret:   RET
@kpad:  CMPI2   r5, $64                 ; the ISO key left of Z: backslash, with Shift |
        B       NE, @kp
        MOVI2   r7, 92                  ; backslash
        MOVI2   r6, $22
        AND2    r6, r1
        B       EQ, @ctrl
        MOVI2   r7, 124                 ; |
        B       A, @ctrl
@kp:    B       HI, @ret                ; above $64: no character
        CMPI2   r5, $58                 ; / * - + Enter: always their character
        B       LS, @kpch
        LDR3    r4, r24, D_LOCKS        ; 1 .. 9, 0, .: Num Lock (bit 0), and Shift
        MOVI2   r6, 1                   ; turns it the other way
        AND2    r4, r6
        MOVI2   r6, $22
        AND2    r6, r1
        B       EQ, @kpnl
        MOVI2   r6, 1
        XOR2    r4, r6
@kpnl:  CMPI2   r4, 0
        B       NE, @kpch               ; the digits
        LDR3    r4, r30, G_KSPEC        ; else the key of the middle block (0: none)
        ADDI2   r4, kbd_kpnav - kbd_special - $59
        ADD2    r4, r5
        LDRB    r26, r4
        B       A, @seq
@kpch:  LDR3    r4, r30, G_KSPEC        ; the keypad's character
        ADDI2   r4, kbd_keypad - kbd_special - $54
        ADD2    r4, r5
        LDRB    r29, r4
        B       A, inq_put

; ================================================================ the exceptions
; The program is given up where it was: THROW (to QUIT's CATCH, which says what it
; was). r0 = the code for throw_r0; G_EXCPC = where it happened. An exception runs on
; the stacks in use: a task's, or the interrupts' in a handler (throw_r0 leaves the
; interrupt first).
exc_undef:
        MOV2    r0, R
        STR3    r0, r30, G_EXCPC
        MOVI2   r0, -128
        ADD2    r0, r0                  ; -256
        B       A, throw_r0
exc_heap:
        MOV2    r0, R
        STR3    r0, r30, G_EXCPC
        MOVI2   r0, -128
        ADD2    r0, r0
        ADDI2   r0, -1                  ; -257
        B       A, throw_r0
exc_povf:
        MOVI2   r0, -3
        B       A, throw_r0
exc_punf:
        MOVI2   r0, -4
        B       A, throw_r0
exc_rovf:
        MOVI2   r0, -5
        B       A, throw_r0
exc_runf:
        MOVI2   r0, -6
        B       A, throw_r0
exc_lovf:                               ; the Lisp stack (LSP): -276, -277
        MOV2    r0, R
        STR3    r0, r30, G_EXCPC
        MOVI2   r0, -128
        ADD2    r0, r0
        ADDI2   r0, -20                 ; -276
        B       A, throw_r0
exc_lunf:
        MOV2    r0, R
        STR3    r0, r30, G_EXCPC
        MOVI2   r0, -128
        ADD2    r0, r0
        ADDI2   r0, -21                 ; -277
        B       A, throw_r0
irq_other:                              ; (throw_r0: EOI, out of the interrupt)
exc_other:
        MOV2    r0, R
        STR3    r0, r30, G_EXCPC
        MOVI2   r0, -128
        ADD2    r0, r0
        ADDI2   r0, -2                  ; -258
        B       A, throw_r0

; ================================================================ COLD
; From the loader: VEC = 0, E = 0, I = 0, r1 = where the image came from, r14 = the row the
; loader would write next (0: from the word COLD). COLD sets up the system area (memory.md), OPERATOR, the
; devices' interrupts, and starts QUIT.
cold:   CLRE
        MOV2    r20, r1                 ; the boot source
        MOV2    r21, r14                ; the loader's row
        LIT     GP_BASE
        MOVR    r30, T
        LIT     OP_UP
        MOVR    r31, T
        LIT     OP_S0
        MOVR    PSP, T
        LIT     OP_R0
        MOVR    RSP, T
        MOVI2   r0, 0                   ; no checks while it is set up
        MOV2    PSPL, r0
        MOV2    PSPH, r0
        MOV2    RSPL, r0
        MOV2    RSPH, r0

        ; ---- the globals and OPERATOR's user area: all 0
        LIT     GLOBALS
        MOVR    r0, T
        MOVI2   r1, 0
        MOVI2   r2, 127
        ADDI2   r2, 127
        INCR    r2                      ; 255: 256 words
@clr1:  STR     r1, r0
        INCWR   r0
        NEXT    r2, @clr1
        LIT     OPERATOR
        MOVR    r0, T
        MOVI2   r2, 127                 ; 128 words
@clr2:  STR     r1, r0
        INCWR   r0
        NEXT    r2, @clr2

        ; ---- the globals
        LIT     -$10000                 ; $FFFF_0000
        STR3    T, r30, G_UART
        LIT     -$FC00                  ; $FFFF_0400
        STR3    T, r30, G_IRQC
        LIT     -$4000                  ; $FFFF_C000
        STR3    T, r30, G_VIDEO
        CALL    win_init                ; the text window, as the video unit has it
        LIT     -$FA00                  ; $FFFF_0600
        STR3    T, r30, G_KBD
        LIT     -$FE00                  ; $FFFF_0200
        STR3    T, r30, G_BOARD
        LIT     -$F900                  ; $FFFF_0700
        STR3    T, r30, G_TIMER
        LIT     -$F700                  ; $FFFF_0900
        STR3    T, r30, G_I2C
        LIT     $303
        STR3    T, r30, G_T0ACK
        LIT     INQ
        STR3    T, r30, G_INQB
        LIT     OUTQ
        STR3    T, r30, G_OUTQB
        LIT     INQ_SIZE - 1
        STR3    T, r30, G_QMASK
        LIT     DRIVERS
        STR3    T, r30, G_DRV
        LIT     kbd_table
        STR3    T, r30, G_KTAB
        LIT     kbd_special
        STR3    T, r30, G_KSPEC
        LIT     (INK_GREEN << 24) + (PAPER_BLACK << 16)
        STR3    T, r30, G_COLOURS
        LIT     60                      ; the clock: 60 frames a second, from midnight
                                        ; of DAYS 0, 2020-01-01 (the globals are 0)
        STR3    T, r30, G_VRATE
        LIT     86400
        STR3    T, r30, G_DAY
        LIT     HEAP0
        STR3    T, r30, G_HEAP
        LIT     DICT_END
        STR3    T, r30, G_DICTEND
        LIT     LHEAP0                  ; the split of the free memory: the FORTH heap
        LDA     r0, LISP_HEAP           ; HEAP0 .. LHEAP0, the Lisp heap LHEAP0 ..
        STR3    T, r0, 0
        CALL    heap_init               ; the FORTH heap empty: one free block
        STR3    r20, r30, G_BOOTED
        LDA     r0, INLINE_MAX          ; colon words of up to 15 bytes are inlined
        MOVI2   r1, 15
        STR     r1, r0
        LDA     r0, wl_init             ; the four word lists: only the kernel's words
        LDA     r1, WL_FORTH
        LDA     r2, 4 * NTHREADS        ; (128: too big for MOVI2)
@wls:   LDR     r3, r0
        STR     r3, r1
        INCWR   r0
        INCWR   r1
        DECR    r2
        B       NE, @wls
        LIT     LEAVES
        STR3    T, r30, G_LSP
        LIT     -$F500                  ; $FFFF_0B00: the SD card, not started yet
        STR3    T, r30, G_SD
        MOVI2   r0, -1
        STR3    r0, r30, G_SDHC
        CALL    empty_bufs              ; no block in the buffers
        CALL    pins_clear
        LDR3    r0, r30, G_DRV          ; the keyboard's state
        MOVI2   r1, 0
        STR3    r1, r0, D_PREV
        STR3    r1, r0, D_PREV + 4
        STR3    r1, r0, D_LOCKS
        STR3    r1, r0, D_MOUSE         ; the mouse not followed (MOUSE-ON)
        STR3    r1, r0, D_RKEY          ; no key repeating
        STR3    r1, r0, D_RCNT
        STR3    r1, r0, D_RMOD
        LDA     r3, S1VARS              ; the second serial port: its queue empty
        STR3    r3, r0, D_S1
        STR3    r1, r3, S1_HEAD
        STR3    r1, r3, S1_TAIL
        STR3    r1, r3, S1_LOST
        LIT     -$FF00                  ; $FFFF_0100
        STR3    T, r3, S1_IO
        LIT     S1Q
        STR3    T, r3, S1_QB
        LDA     r2, 500                 ; KEY-DELAY: 500 ms before the first repeat
        STR3    r2, r0, D_RDELAY
        MOVI2   r2, 33                  ; KEY-RATE: then one every 33 ms (30 a second)
        STR3    r2, r0, D_RRATE
        LDA     r2, 250                 ; BREAK-MS
        STR3    r2, r30, G_BRKMS

        ; ---- the screen. After a reset (r14 in the text): the loader's lines stay, the
        ;      cursor on the row below them. The word COLD (r14 = 0): cleared, the
        ;      cursor at the text window's top
        LIT     TEXT
        MOVR    r0, T
        CMP2    r21, r0
        B       LO, @clear
        LIT     TEXT_END
        MOVR    r1, T
        CMP2    r21, r1
        B       HS, @clear
        SUB3    r3, r21, r0
        MOVI2   r2, 0
        LIT     320
        MOVR    r4, T
@div:   CMP2    r3, r4
        B       LO, @row
        SUB2    r3, r4
        INCR    r2
        B       A, @div
@clear: CALL    w_cls
        B       A, @oper
@row:   LDR3    r0, r30, G_WTOP         ; inside the text window
        CMP2    r2, r0
        B       HS, @intop
        MOV2    r2, r0
@intop: LDR3    r1, r30, G_WROWS
        ADD2    r0, r1
        DECR    r0
        MINU2   r2, r0
        STR3    r2, r30, G_ROW
@oper:

        ; ---- OPERATOR: its user area, linked to itself
        MOVI2   r0, 1
        STR3    r0, r31, U_STATUS
        STR3    r31, r31, U_LINK
        LIT     OP_S0
        STR3    T, r31, U_S0
        LIT     OP_R0
        STR3    T, r31, U_R0
        LIT     OP_PSTACK - 4 + 1       ; PSPL: the full stack (check on)
        STR3    T, r31, U_PSPL
        LIT     OP_S0 + 1               ; PSPH: the empty stack
        STR3    T, r31, U_PSPH
        LIT     OP_RSTACK + RS_HEADROOM - 4 + 1
        STR3    T, r31, U_RSPL
        LIT     OP_R0 + 1
        STR3    T, r31, U_RSPH
        MOVI2   r0, 10
        STR3    r0, r31, U_BASE
        LIT     __BSS_END__             ; HERE: right after the kernel
        STR3    T, r31, U_DP
        LIT     OP_TIB
        STR3    T, r31, U_TIB
        LIT     OP_WORD
        STR3    T, r31, U_WORD
        LIT     OP_HOLD
        STR3    T, r31, U_HOLD
        STR3    T, r31, U_HLD
        LIT     OP_PAD
        STR3    T, r31, U_PAD
        LIT     WL_FORTH                ; the FORTH word list
        STR3    T, r31, U_CURRENT       ; fs_text defines into FORTH, and finds
        STR3    T, r31, U_CONTEXT + 4   ; the system's variables and the hardware's
        LIT     WL_SYSTEM               ; words: the search order SYSTEM FORTH
        STR3    T, r31, U_CONTEXT       ; COMPUTER (COLD makes it FORTH COMPUTER
        LIT     WL_COMPUTER             ; after it)
        STR3    T, r31, U_CONTEXT + 8
        MOVI2   r0, 3
        STR3    r0, r31, U_NORDER
        LIT     w_pkey
        STR3    T, r31, U_KEY
        LIT     w_pemit
        STR3    T, r31, U_EMIT

        ; ---- the interrupts' stacks (I = 0: the i-names are theirs), their limits on
        LDA     r0, I_S0
        MOV2    iPSP, r0
        LDA     r0, I_PSTACK - 4 + 1
        MOV2    iPSPL, r0
        LDA     r0, I_S0 + 1
        MOV2    iPSPH, r0
        LDA     r0, I_R0
        MOV2    iRSP, r0
        LDA     r0, I_RSTACK - 4 + 1
        MOV2    iRSPL, r0
        LDA     r0, I_R0 + 1
        MOV2    iRSPH, r0

        ; ---- the stacks' limits: from now on the hardware checks them
        LDR3    r0, r31, U_PSPL
        MOV2    PSPL, r0
        LDR3    r0, r31, U_PSPH
        MOV2    PSPH, r0
        LDR3    r0, r31, U_RSPL
        MOV2    RSPL, r0
        LDR3    r0, r31, U_RSPH
        MOV2    RSPH, r0

        ; ---- LISP: the CONS heap is the Lisp heap (LHEAP0 .. HEAP_END) for now
        LIT     LHEAP0 + 1
        MOVR    L, T
        LIT     HEAP_END - 7
        MOVR    HLIM, T

        ; ---- the interrupts: the serial port (RXIE), the frame, the keyboard
        LDR3    r0, r30, G_UART
        MOVI2   r1, 1
        STR3    r1, r0, 12              ; CTRL: RXIE
        LDR3    r0, r30, G_VIDEO
        MOVI2   r1, 2
        STR3    r1, r0, $2C             ; IRQ_CTRL: FIE
        STR3    r1, r0, $30             ; IRQ_STATUS: FRAME cleared
        LDR3    r0, r30, G_KBD
        MOVI2   r1, 5
        STR3    r1, r0, 24              ; CTRL: KIE, TXEN
        LDR3    r2, r30, G_DRV          ; Num Lock on, as a PC starts, and its LED
        MOVI2   r1, 1
        STR3    r1, r2, D_LOCKS
        STR3    r1, r0, 20              ; LEDS
        LDR3    r5, r30, G_TIMER        ; timer 0: every millisecond (MILLIS)
        MOVI2   r0, 0
        STR3    r0, r5, 0               ; T0CTRL: stopped
        LDR3    r0, r5, 32              ; FREQ: the processor's ticks a second
        MOVI2   r1, 0
        LDA     r2, 1000
        CALL    udiv                    ; r0 = FREQ / 1000 (udiv keeps r5)
        STR3    r0, r5, 4               ; T0PERIOD: 1 ms (the count starts again)
        LDR3    r0, r30, G_T0ACK
        STR3    r0, r5, 0               ; T0CTRL: F, OVR cleared; EN, IE
        LDR3    r0, r30, G_IRQC
        LDA     r1, %1000010101001010
        STR3    r1, r0, 4               ; MASK: lines 1, 3, 6, 8, 10, 15 (8: the second
                                        ; serial port, UART1-OPEN sets its RXIE; 15:
                                        ; RTC-LOAD sets SECIE)
        SETE

        CALL    peep_init
        PUSHL   fsource                 ; the words written in FORTH (fs_text)
        CALL    w_catch
        CMPI2   T, 0
        B       EQ, @fok
        CALL    error_msg               ; (what went wrong, and on)
        LDR3    r0, r31, U_S0
        MOV2    PSP, r0
        B       A, @fdone
@fok:   DROP
@fdone: CALL    only_forth              ; also when fs_text stopped in the middle
        ZDOTQ   "flo32 FORTH, "
        CALL    w_unused
        CALL    w_udot
        ZDOTQ   "bytes free"
        CALL    w_cr
        CALL    crc_init
        PUSHL   sysload                 ; the system's block: the vocabulary FILE
        CALL    w_catch                 ; (under CATCH; an error is shown, and the
        CMPI2   T, 0                    ; startup block still comes)
        B       EQ, @sok
        CALL    error_msg
        LDR3    r0, r31, U_S0
        MOV2    PSP, r0
        CALL    only_forth
        B       A, @sdone
@sok:   DROP
@sdone: PUSHL   autoload                ; the card's startup block (under CATCH)
        CALL    w_catch
        CMPI2   T, 0
        B       EQ, @ok
        CALL    error_msg
        B       A, w_quit
@ok:    DROP
        B       A, w_quit

; only_forth: the search order FORTH COMPUTER, the definitions into FORTH (ONLY FORTH
; DEFINITIONS). Uses r0.
only_forth:
        LDA     r0, WL_FORTH
        STR3    r0, r31, U_CURRENT
        STR3    r0, r31, U_CONTEXT
        LDA     r0, WL_COMPUTER
        STR3    r0, r31, U_CONTEXT + 4
        MOVI2   r0, 2
        STR3    r0, r31, U_NORDER
        RET

; sysload: the first block of the range SYSTEM LOADed, when it is a source block (the
; vocabulary FILE: source/file.fb, make system); nothing with S2 held at reset, or
; without a card, a volume, the range SYSTEM or a source block there
sysload:
        LDR3    r0, r30, G_BOARD        ; BUTTONS: S2
        LDR3    r1, r0, 4
        MOVI2   r2, 2
        AND2    r1, r2
        B       NE, @r
        CALL    sd_start
        CMPI2   r0, 0
        B       NE, @r                  ; no card
        PUSHL   0
        CALL    w_block
        LDR     r0, T
        DROP
        LDA     r1, VOL_MAGIC
        CMP2    r0, r1
        B       NE, @r                  ; no volume
        PUSHL   str_system
        PUSHL   6
        CALL    range_find
        CMPI2   T, 0
        B       EQ, @drop               ; no range SYSTEM
        LDR3    T, T, 8                 ; its first block
        DUP
        CALL    w_block
        LDR     r0, T
        DROP
        LDA     r1, SRC_MAGIC
        CMP2    r0, r1
        B       NE, @drop               ; not a source block
        ZDOTQ   "system block "
        DUP
        CALL    udot0
        CALL    w_cr
        B       A, w_load
@drop:  DROP
@r:     RET

; fsource: the FORTH source in the kernel (wordlists.fs, asm.fs, editor.fs) EVALUATEd,
; its words compiled
fsource:
        DUP
        LIT     fs_text
        DUP
        LIT     fs_end - fs_text
        B       A, w_evaluate

; autoload: the volume's startup block, LOADed; nothing with S2 held at reset, or
; without a card or a volume
autoload:
        LDR3    r0, r30, G_BOARD        ; BUTTONS: S2
        LDR3    r1, r0, 4
        MOVI2   r2, 2
        AND2    r1, r2
        B       NE, @s2
        CALL    sd_start
        CMPI2   r0, 0
        B       NE, @r                  ; no card
        PUSHL   0
        CALL    w_block
        LDR     r0, T
        LDA     r1, VOL_MAGIC
        CMP2    r0, r1
        B       NE, @drop               ; no volume
        LDR3    T, T, VOL_STARTUP
        CMPI2   T, 0
        B       EQ, @drop
        ZDOTQ   "startup block "
        DUP
        CALL    udot0
        CALL    w_cr
        B       A, w_load
@drop:  DROP
@r:     RET
@s2:    ZDOTQ   "S2: no startup block"
        B       A, w_cr

; crc_init: CRC_TAB for the CRC-32 (the reflected polynomial $EDB88320), C16_TAB for the
; SD card's CRC16 (x^16 + x^12 + x^5 + 1): its halfwords with the two bytes exchanged, so
; that a word goes in as it is in memory (sd_wdata)
crc_init:
        LDA     r0, CRC_TAB
        MOVI2   r1, 0
        LDA     r5, $EDB88320
        MOVI2   r7, 127
        ADDI2   r7, 127
        INCR    r7                      ; 256 entries
@i:     MOV2    r2, r1
        MOVI2   r3, 7
@b:     MOVI2   r4, 1
        AND3    r4, r2, r4
        MOVI2   r6, 1
        LSR2    r2, r6
        CMPI2   r4, 0
        B       EQ, @n
        XOR2    r2, r5
@n:     NEXT    r3, @b
        STR     r2, r0
        INCWR   r0
        INCR    r1
        NEXT    r7, @i
        LDA     r0, C16_TAB
        LDA     r5, $11021
        MOVI2   r6, 1
        MOVI2   r8, 8
        MOVI2   r1, 0
        LDA     r7, 255
@j:     LSL3    r2, r1, r8              ; the byte on top of the 16 bits
        MOVI2   r3, 7
@c:     LSL2    r2, r6
        MOVI2   r4, 16
        LSR3    r4, r2, r4              ; a 1 out at the top?
        CMPI2   r4, 0
        B       EQ, @z
        XOR2    r2, r5
@z:     NEXT    r3, @c
        LSR3    r4, r2, r8
        LSL2    r2, r8
        OR3     r2, r2, r4              ; (STRH takes the low 16 bits)
        STRH    r2, r0
        ADDI2   r0, 2
        INCR    r1
        NEXT    r7, @j
        RET

; crc32: r1 = the CRC-32 of r3 bytes from r2 on. Uses r1 .. r7.
crc32:  MOVI2   r1, -1
crc32_on:                               ; r1 = the CRC so far, inverted: on from there
        LDA     r7, CRC_TAB
@l:     CMPI2   r3, 0
        B       EQ, @e
        LDRB    r4, r2
        XOR2    r4, r1
        MOVI2   r6, 24                  ; its low byte, times 4
        LSL2    r4, r6
        MOVI2   r6, 22
        LSR2    r4, r6
        ADD2    r4, r7
        LDR     r4, r4
        MOVI2   r6, 8
        LSR2    r1, r6
        XOR2    r1, r4
        INCR    r2
        DECR    r3
        B       A, @l
@e:     MOVI2   r6, -1
        XOR2    r1, r6
        RET

; udot0 ( u -- ): u without a space
udot0:  PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        CALL    w_numgreater
        B       A, w_type

; type_clean ( a n -- ): n characters, control codes (and 0) as spaces
type_clean:
        CMPI2   T, 0
        B       LE, @d
@l:     OVER
        LDRB    T, T
        CMPI2   T, ' '
        B       HS, @p
        MOVI2   T, ' '
@p:     CALL    w_emit
        INCR    S
        DEC
        B       NE, @l
@d:     DROP
        DROP
        RET

; ================================================================ the screen
; The cursor's cell: r0 = TEXT + m * 320 + COL * 4, m the row of text that the
; screen's row ROW shows (the text window). Uses r1 .. r4.
cell_addr:
        LDR3    r1, r30, G_ROW
        CALL    text_row
        CALL    row_addr
        LDR3    r3, r30, G_COL
        ADD2    r3, r3
        ADD2    r3, r3
        ADD2    r0, r3
        RET

; text_row: r1, a row of the screen, becomes the row of text it shows: in the text
; window WTOP + (r1 - WTOP + WOFF) mod WROWS, outside it r1. Uses r2 .. r4.
text_row:
        LDR3    r2, r30, G_WTOP
        CMP2    r1, r2
        B       LO, @ret
        LDR3    r4, r30, G_WROWS
        ADD3    r3, r2, r4              ; r3: the row below the window
        CMP2    r1, r3
        B       HS, @ret
        LDR3    r2, r30, G_WOFF
        ADD2    r1, r2
        CMP2    r1, r3
        B       LO, @ret
        SUB2    r1, r4
@ret:   RET

; row_addr: r0 = TEXT + r1 * 320, row r1 of the text. Uses r2, r3.
row_addr:
        MOVI2   r2, 6
        LSL3    r3, r1, r2              ; row * 64
        MOVI2   r2, 8
        LSL3    r0, r1, r2              ; row * 256
        ADD2    r0, r3
        MOVI2   r2, TEXT >> 16
        MOVI2   r3, 16
        LSL2    r2, r3
        ADD2    r0, r2
        RET

; set_scroll: the video unit's SCROLL from WTOP, WROWS, WOFF. Uses r1 .. r3.
set_scroll:
        LDR3    r1, r30, G_WOFF
        MOVI2   r3, 8
        LSL2    r1, r3
        LDR3    r2, r30, G_WROWS
        OR2     r1, r2
        LSL2    r1, r3
        LDR3    r2, r30, G_WTOP
        OR2     r1, r2
        LDR3    r2, r30, G_VIDEO
        STR3    r1, r2, V_SCROLL
        RET

; win_init: the text window from the video unit's SCROLL (COLD keeps it, the screen
; as it is); none there (after the FPGA is loaded or the loader ran): the whole
; screen. Uses r0 .. r3.
win_init:
        LDR3    r0, r30, G_VIDEO
        LDR3    r0, r0, V_SCROLL
        MOVI2   r3, 63
        AND3    r1, r0, r3              ; TOP
        STR3    r1, r30, G_WTOP
        MOVI2   r2, 8
        LSR2    r0, r2
        AND3    r1, r0, r3              ; ROWS
        STR3    r1, r30, G_WROWS
        LSR2    r0, r2
        AND2    r0, r3                  ; OFFSET
        STR3    r0, r30, G_WOFF
        CMPI2   r1, 0
        B       NE, set_scroll
        STR3    r1, r30, G_WTOP         ; none: rows 0 .. 59
        STR3    r1, r30, G_WOFF
        MOVI2   r1, 60
        STR3    r1, r30, G_WROWS
        B       A, set_scroll

; scr_putc: the character r0 onto the screen at the cursor. CR, LF, BS move the
; cursor; other control codes are left out. The code goes into the cell as it is: in
; font 0 (Latin-1) the character itself; in fonts 1 and 2 (PETSCII) a PET screen code.
; Uses r0 .. r9 and T (kept).
scr_putc:
        CMPI2   r0, 13
        B       EQ, @cr
        CMPI2   r0, 10
        B       EQ, scr_lf
        CMPI2   r0, 8
        B       EQ, @bs
        CMPI2   r0, 32
        B       LO, @ret
        LDR3    r1, r30, G_COLOURS
        OR3     r9, r0, r1
        CALL    cell_addr
        STR     r9, r0
        LDR3    r1, r30, G_COL
        INCR    r1
        STR3    r1, r30, G_COL
        CMPI2   r1, 80
        B       LO, @ret
        MOVI2   r1, 0
        STR3    r1, r30, G_COL
        B       A, scr_lf
@cr:    MOVI2   r1, 0
        STR3    r1, r30, G_COL
        RET
@bs:    LDR3    r1, r30, G_COL
        CMPI2   r1, 0
        B       EQ, @ret
        DECR    r1
        STR3    r1, r30, G_COL
@ret:   RET

; scr_lf: the cursor one row down; from the text window's last row the window
; scrolls up. Below the window it goes down to row 59 and stays there.
scr_lf: LDR3    r1, r30, G_ROW
        INCR    r1
        LDR3    r2, r30, G_WTOP
        LDR3    r3, r30, G_WROWS
        ADD2    r2, r3                  ; the row below the window
        CMP2    r1, r2
        B       EQ, scroll              ; the cursor stays on the last row
        CMPI2   r1, 60
        B       LO, @ok
        MOVI2   r1, 59
@ok:    STR3    r1, r30, G_ROW
        RET

; scroll: the text window up by one row, in the video unit (WOFF + 1, round), its
; new last row blank: 80 words written, nothing copied. Uses r0 .. r4, r7, T (kept).
scroll: LDR3    r1, r30, G_WOFF
        INCR    r1
        LDR3    r2, r30, G_WROWS
        CMP2    r1, r2
        B       LO, @off
        MOVI2   r1, 0
@off:   STR3    r1, r30, G_WOFF
        CALL    set_scroll
        LDR3    r1, r30, G_WTOP         ; the window's last row
        LDR3    r2, r30, G_WROWS
        ADD2    r1, r2
        DECR    r1
        CALL    text_row
        CALL    row_addr
        MOV2    r4, r0
        MOVI2   r7, 79                  ; its 80 cells blank
; blank_words: r7 + 1 words from r4 on blank (a space in the colours). Uses r1, r2, r4,
; one cell of the return stack; r7 is kept.
blank_words:
        LDR3    r1, r30, G_COLOURS
        MOVI2   r2, ' '
        OR2     r1, r2
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r7
        .align  16
@l:     STR     r1, r4
        INCWR   r4
        UNEXT   @l
        RET

; the cursor: the cell's FLASH bit set while KEY waits (it flashes at BLINK-RATE!)
cursor_on:
        LDR3    r0, r30, G_CURSOR
        CMPI2   r0, 0
        B       NE, cursor_ret
        MOVI2   r0, 1
        STR3    r0, r30, G_CURSOR
        B       A, cursor_flip
cursor_off:
        LDR3    r0, r30, G_CURSOR
        CMPI2   r0, 0
        B       EQ, cursor_ret
        MOVI2   r0, 0
        STR3    r0, r30, G_CURSOR
cursor_flip:                            ; uses r0 .. r4
        CALL    cell_addr
        LDR     r1, r0                  ; ink (byte 3), paper (byte 2), font, code
        LDA     r4, FLASH
        XOR2    r1, r4                  ; the cell's FLASH: the video unit swaps its
        STR     r1, r0                  ; ink and paper at BLINK-RATE!
cursor_ret:
        RET

; ---------------------------------------------------------------- text and graphics
; The pixels (PIXELS + y * 640 + x) are the screen's own: they do not scroll. Which of
; the two layers an 8 x 8 block shows is in its text cell, bits 13..12, the LAYER: 0 the
; text alone, 1 the graphics alone, 2 the graphics over the text (by their alpha),
; 3 the ink over the graphics over the paper (../display/video.v). A text cell is reached
; through text_row, as the cursor's is.

; pix_addr: r0 = x, r1 = y: r2 = the pixel's address, r3 = 0; outside the screen
; (x >= 640 or y >= 480, unsigned: a negative one too) r3 = -1. Uses r4, r5.
pix_addr:
        MOVI2   r3, -1
        MOVI2   r4, 5
        MOVI2   r5, 7
        LSL2    r4, r5                  ; 640
        CMP2    r0, r4
        B       HS, @ret
        MOVI2   r4, 15
        MOVI2   r5, 5
        LSL2    r4, r5                  ; 480
        CMP2    r1, r4
        B       HS, @ret
        MOVI2   r4, 9
        LSL3    r2, r1, r4              ; y * 512
        MOVI2   r4, 7
        LSL3    r5, r1, r4              ; y * 128
        ADD2    r2, r5
        ADD2    r2, r0
        MOVI2   r4, PIXELS >> 16
        MOVI2   r5, 16
        LSL2    r4, r5
        ADD2    r2, r4
        MOVI2   r3, 0
@ret:   RET

; plot: the pixel r0, r1 (x, y) in the colour r7; outside the screen nothing.
; Uses r2 .. r5.
plot:   CALL    pix_addr
        CMPI2   r3, 0
        B       NE, @ret
        STRB    r7, r2
@ret:   RET

; layer_cells: the LAYER r6 (0 .. 3) into r7 + 1 cells from r4 on, the characters kept.
; Uses r1 .. r3, r4, r6, r7.
layer_cells:
        MOVI2   r1, 12
        LSL2    r6, r1                  ; into its place
        LDA     r3, LAYERS
        MOVI2   r1, -1
        XOR2    r3, r1                  ; all the cell's bits but the LAYER
@l:     LDR     r1, r4
        AND2    r1, r3
        OR2     r1, r6
        STR     r1, r4
        INCWR   r4
        NEXT    r7, @l
        RET

; layer_row: row r1's 80 blocks get the LAYER r0 (0 .. 3); a row >= 60: nothing.
; Uses r0 .. r4, r6, r7.
layer_row:
        CMPI2   r1, 60
        B       HS, layer_ret
        MOV2    r6, r0
        CALL    text_row
        CALL    row_addr
        MOV2    r4, r0
        MOVI2   r7, 79
        B       A, layer_cells

; layer_all: every block gets the LAYER r0. Uses r1 .. r4, r6, r7.
layer_all:
        MOV2    r6, r0
        MOVI2   r4, TEXT >> 16
        MOVI2   r2, 16
        LSL2    r4, r2
        LDA     r7, 60 * 80 - 1
        B       A, layer_cells

; layer_cell: the block of row r1, column r2 gets the LAYER r0; outside the screen
; nothing. Uses r0 .. r7.
layer_cell:
        CMPI2   r1, 60
        B       HS, layer_ret
        CMPI2   r2, 80
        B       HS, layer_ret
        MOV2    r6, r0
        MOV2    r5, r2
        CALL    text_row
        CALL    row_addr
        MOVI2   r2, 2
        LSL3    r4, r5, r2
        ADD2    r4, r0
        MOVI2   r7, 0
        B       A, layer_cells
layer_ret:
        RET

; layer_col: column r2 of every row gets the LAYER r0. Uses r0 .. r9, r11.
layer_col:
        MOV2    r8, r0
        MOV2    r9, r2
        MOVI2   r11, 59
@l:     MOV2    r0, r8
        MOV2    r1, r11
        MOV2    r2, r9
        CALL    layer_cell
        NEXT    r11, @l
        RET

; ================================================================ small helpers
; zdotq: prints the string that follows the call (ending with 0) and goes on after it
zdotq:  DUP
        MOVR    T, R
@l:     DUP
        LDRB    T, T
        CMPI2   T, 0
        B       EQ, @end
        CALL    w_emit
        INC
        B       A, @l
@end:   DROP
        INC
        MOVR    R, T
        DROP
        RET

; ztype ( a -- ): the string at a, ending with 0
ztype:  DUP
        LDRB    T, T
        CMPI2   T, 0
        B       EQ, @end
        CALL    w_emit
        INC
        B       A, ztype
@end:   DROP
        DROP
        RET

; udiv: {r1, r0} / r2 (64 / 32 bits, unsigned, r2 not 0): r1, r0 the quotient, r3 the
; remainder. Uses r4, r10, r11, TMPL, the flags; T and S kept.
; The high word is divided on its own only when it is not below r2 (@big): for a single
; number (#, SM/REM after S>D) it is 0, and for most doubles below r2; then the quotient's high
; word is 0 and the high word is the remainder so far. The low word: 33 DIVS in a row, a
; tick each, no loop (2026-12-20; before: two loops of DIVS NEXT, 4 ticks a step, 264).
udiv:   MOV2    r10, T
        MOV2    r11, S
        MOV2    S, r2
        CMP2    r1, r2
        B       HS, @big
        MOV2    T, r1                   ; the remainder so far
        MOVI2   r1, 0                   ; the quotient's high word
@low:   MOV2    TMPL, r0                ; {remainder, r0} / r2
        MOVI2   ST, 0                   ; C = 0
        .rept   33
        DIVS
        .endr
        RORC                            ; T = the remainder
        MOV2    r3, T
        MOV2    r0, TMPL
        MOV2    T, r10
        MOV2    S, r11
        RET
@big:   MOVI2   T, 0                    ; the high word first: {0, r1} / r2
        MOV2    TMPL, r1
        MOVI2   ST, 0
        MOVI2   r4, 32                  ; 33 steps
@h:     DIVS
        NEXT    r4, @h
        RORC
        MOV2    r1, TMPL
        B       A, @low

divzero:
        MOVI2   r0, -10
        B       A, throw_r0

; ================================================================ the SD card
; The card in SPI mode, as the boot loader starts it (../computer/boot.s): SDHC and
; SDXC (block addresses), SDSC (byte addresses, CMD16). Started when it is first used
; (G_SDHC = -1), and again after an error. Leaf routines: r12 = the card, r11 = -1;
; they use r0 .. r12 (and r13 in LDA). r0 = 0 when it went well.

; sd_xfer: the byte r1 out, the byte that came in into r1
sd_xfer:
        STR     r1, r12
        LDR     r1, r12
        RET

; sd_cmd: command r1 with the argument r2, its CRC7 worked out (the card checks it: CMD59
; in sd_init); r1 = the answer R1 (bit 7 set: none came; 8: it got a wrong CRC). Uses
; r1 .. r6. sd_send only sends it, sd_answer waits for R1.
sd_cmd: CALL    sd_send
        B       A, sd_answer
sd_send:
        MOV2    r4, r1
        MOVI2   r1, -1                  ; a byte of $FF first
        CALL    sd_xfer
        MOVI2   r5, $40
        OR3     r1, r4, r5
        MOVI2   r5, 24
        LSL3    r3, r1, r5              ; the CRC7 in r3, its 7 bits on top
        STR     r1, r12
        STR3    r2, r12, 4              ; DATA32: the argument, high byte first
        MOVI2   r5, 1
        LDA     r6, $12000000           ; x^7 + x^3 + 1
        MOVI2   r4, 39                  ; 8 bits of the command, 32 of the argument
@bit:   CMPI2   r4, 31
        B       NE, @s
        XOR2    r3, r2
@s:     CMPI2   r3, 0
        B       LT, @one
        LSL2    r3, r5
        NEXT    r4, @bit
        B       A, @end
@one:   LSL2    r3, r5
        XOR2    r3, r6
        NEXT    r4, @bit
@end:   MOVI2   r4, 24
        LSR3    r1, r3, r4
        OR2     r1, r5                  ; the end bit
        B       A, sd_xfer
sd_answer:
        MOVI2   r5, 16                  ; the answer: within 8 bytes, give it 16
        MOVI2   r6, 64
        ADD2    r6, r6                  ; $80
@poll:  MOVI2   r1, -1
        CALL    sd_xfer
        AND3    r4, r1, r6
        B       EQ, @got
        DECR    r5
        B       NE, @poll
@got:   RET

; sd_close: CS off (and 21 MHz), a byte of clocks so the card lets go of MISO
sd_close:
        MOVI2   r1, 0
        STR3    r1, r12, 8
        MOVI2   r1, -1
        B       A, sd_xfer

; sd_fail: the card closed, to be started again next time; r0 = 1
sd_fail:
        CALL    sd_close
        MOVI2   r0, -1
        STR3    r0, r30, G_SDHC
        MOVI2   r0, 0
        STR3    r0, r30, G_SDBLKS
        MOVI2   r0, 1
        RET

; sd_start: r12, r11 set, and the card started if it is not yet
sd_start:
        LDR3    r12, r30, G_SD
        MOVI2   r11, -1
        LDR3    r0, r30, G_SDHC
        CMPI2   r0, 0
        B       LT, sd_init
        MOVI2   r0, 0
        RET

; sd_init: reset to SPI mode at 396 kHz, CMD0, CMD8, ACMD41 until ready, CMD58 (SDHC?)
; or CMD16, CMD9 and CMD10 (the CSD and the CID, into SD_CSD and SD_CID); then 21 MHz.
; G_SDHC = 1 or 0, G_SDBLKS the capacity. Uses r1 .. r8 (not r9, r10: sd_read's).
sd_init:
        LDA     r1, SD_SLOW             ; CS off, 396 kHz
        STR3    r1, r12, 8
        MOVI2   r7, 9                   ; 80 clocks with CS off
@clk:   MOVI2   r1, -1
        CALL    sd_xfer
        NEXT    r7, @clk
        LDA     r1, SD_SLOW + 1         ; CS on
        STR3    r1, r12, 8
        MOVI2   r8, 50                  ; CMD0 until it says idle. A card that a reset
@cmd0:                                  ; left in the middle of a read sends the rest
        MOVI2   r1, 0                   ; first; in the middle of a write it takes all
        MOVI2   r2, 0                   ; that comes for its data, a CMD0 too: so 600
        CALL    sd_cmd                  ; bytes of $FF between two tries, more than a
        CMPI2   r1, 1                   ; block, and it is no longer busy (12 ms each)
        B       EQ, @idle
        LDA     r7, 599
@skip:  MOVI2   r1, -1
        CALL    sd_xfer
        NEXT    r7, @skip
        DECR    r8
        B       NE, @cmd0
        B       A, sd_fail              ; no card
@idle:
        MOVI2   r1, 8                   ; CMD8: 2.7 .. 3.6 V, the pattern $AA
        LDA     r2, $1AA
        CALL    sd_cmd
        MOVI2   r7, 0                   ; ACMD41's argument: 0 for a version 1 card
        CMPI2   r1, 1
        B       NE, @acmd               ; illegal command: version 1
        STR3    r11, r12, 4             ; R7: four more bytes
        LDR3    r1, r12, 4
        LDA     r2, $FFF
        AND2    r1, r2
        LDA     r2, $1AA
        CMP2    r1, r2
        B       NE, sd_fail             ; not our voltage
        LDA     r7, $40000000           ; HCS: we take SDHC
@acmd:  LDA     r8, 3000                ; about a second
@try:   MOVI2   r1, 55                  ; CMD55: an application command follows
        MOVI2   r2, 0
        CALL    sd_cmd
        MOVI2   r1, 41                  ; ACMD41: start
        MOV2    r2, r7
        CALL    sd_cmd
        CMPI2   r1, 0
        B       EQ, @ready
        DECR    r8
        B       NE, @try
        B       A, sd_fail              ; never got ready
@ready: MOVI2   r8, 0
        CMPI2   r7, 0
        B       EQ, @sdsc               ; version 1: SDSC
        MOVI2   r1, 58                  ; CMD58: the OCR
        MOVI2   r2, 0
        CALL    sd_cmd
        STR3    r11, r12, 4
        LDR3    r1, r12, 4              ; bit 30: CCS, block addresses
        LDA     r2, $40000000
        AND2    r1, r2
        B       EQ, @sdsc
        MOVI2   r8, 1
        B       A, @regs
@sdsc:  MOVI2   r1, 16                  ; CMD16: blocks of 512 bytes
        LDA     r2, 512
        CALL    sd_cmd
@regs:  MOVI2   r1, 59                  ; CMD59: the card checks the CRCs of what it gets
        MOVI2   r2, 1                   ; (one that does not know it: no matter)
        CALL    sd_cmd
        LDA     r7, SD_CSD              ; CMD9: the CSD (the capacity)
        MOVI2   r1, 9
        CALL    sd_reg
        CMPI2   r0, 0
        B       NE, sd_fail
        LDA     r7, SD_CID              ; CMD10: the CID (who made it)
        MOVI2   r1, 10
        CALL    sd_reg
        CMPI2   r0, 0
        B       NE, sd_fail
        CALL    sd_capacity
@fast:  STR3    r8, r30, G_SDHC
        CALL    sd_close
        MOVI2   r0, 0
        RET

; sd_reg: command r1 (CMD9 the CSD, CMD10 the CID): its 16 bytes to r7 on. Uses r0 ..
; r7.
sd_reg: MOVI2   r2, 0
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, @fail
        LDA     r3, 100000              ; the data token $FE
        MOVI2   r5, 127
        ADD2    r5, r5
@tok:   MOVI2   r1, -1
        CALL    sd_xfer
        CMP2    r1, r5
        B       EQ, @data
        DECR    r3
        B       NE, @tok
@fail:  MOVI2   r0, 1
        RET
@data:  MOVI2   r6, 15
@b:     MOVI2   r1, -1
        CALL    sd_xfer
        STRB    r1, r7
        INCR    r7
        NEXT    r6, @b
        MOVI2   r1, -1                  ; the CRC
        CALL    sd_xfer
        MOVI2   r1, -1
        CALL    sd_xfer
        MOVI2   r0, 0
        RET

; sd_capacity: G_SDBLKS = the card's blocks of 512 bytes, from its CSD. Version 2
; (SDHC, SDXC): (C_SIZE + 1) * 1024; version 1 (SDSC): (C_SIZE + 1) << (C_SIZE_MULT + 2
; + READ_BL_LEN - 9). Uses r1 .. r4, r7.
sd_capacity:
        LDA     r7, SD_CSD
        LDRB    r1, r7                  ; CSD_STRUCTURE: bits 127..126
        MOVI2   r2, 6
        LSR2    r1, r2
        CMPI2   r1, 1
        B       NE, @v1
        LDRB3   r1, r7, 7               ; C_SIZE: bits 69..48
        MOVI2   r2, $3F
        AND2    r1, r2
        MOVI2   r2, 16
        LSL2    r1, r2
        LDRB3   r3, r7, 8
        MOVI2   r2, 8
        LSL2    r3, r2
        OR2     r1, r3
        LDRB3   r3, r7, 9
        OR2     r1, r3
        INCR    r1
        MOVI2   r2, 10
        LSL2    r1, r2
        B       A, @set
@v1:    LDRB3   r1, r7, 6               ; C_SIZE: bits 73..62
        MOVI2   r2, 3
        AND2    r1, r2
        MOVI2   r2, 10
        LSL2    r1, r2
        LDRB3   r3, r7, 7
        MOVI2   r2, 2
        LSL2    r3, r2
        OR2     r1, r3
        LDRB3   r3, r7, 8
        MOVI2   r2, 6
        LSR2    r3, r2
        OR2     r1, r3
        INCR    r1
        LDRB3   r3, r7, 9               ; C_SIZE_MULT: bits 49..47
        MOVI2   r2, 3
        AND2    r3, r2
        ADD2    r3, r3
        LDRB3   r4, r7, 10
        MOVI2   r2, 7
        LSR2    r4, r2
        OR2     r3, r4
        LDRB3   r4, r7, 5               ; READ_BL_LEN: bits 83..80
        MOVI2   r2, 15
        AND2    r4, r2
        ADD2    r3, r4
        ADDI2   r3, 2 - 9
        LSL2    r1, r3
@set:   STR3    r1, r30, G_SDBLKS
        RET

; sd_addr: r2 = the address of block r9 for the card (its byte for SDSC)
sd_addr:
        MOV2    r2, r9
        LDR3    r1, r30, G_SDHC
        CMPI2   r1, 0
        B       NE, @r
        MOVI2   r1, 9
        LSL2    r2, r1
@r:     RET

; sd_select: the card started, CS on, r2 = the address of block r9. r0 = 0, or 1: no card
sd_select:
        CALL    sd_start
        CMPI2   r0, 0
        B       NE, @r
        MOVI2   r1, 1                   ; CS on, 21 MHz
        STR3    r1, r12, 8
        CALL    sd_addr
        MOVI2   r0, 0
@r:     RET

; sd_rdata: the next 512 bytes the card sends to r10 on (it moves on). r0 = 0, or 1:
; none came, or 2: its CRC16 is wrong (the hardware takes it along, ../sdcard/sdcard.v;
; a bitstream from before 2027 says it is right). Uses r1, r7, r8.
sd_rdata:
        LDA     r7, 200000              ; the data token $FE, within about 100 ms
        MOVI2   r8, 127
        ADD2    r8, r8                  ; $FE
@tok:   MOVI2   r1, -1
        CALL    sd_xfer
        CMP2    r1, r8
        B       EQ, @data
        DECR    r7
        B       NE, @tok
        MOVI2   r0, 1
        RET
@data:  MOVI2   r1, 1                   ; CTRL as it is (CS, 21 MHz): the CRC from 0
        STR3    r1, r12, 8
        MOVI2   r7, 127                 ; 128 words, as they come (DATA32LE)
@w:     STR3    r11, r12, 12
        LDR3    r1, r12, 12
        STR     r1, r10
        INCWR   r10
        NEXT    r7, @w
        MOVI2   r1, -1                  ; the CRC: after it the hardware's is 0
        CALL    sd_xfer
        MOVI2   r1, -1
        CALL    sd_xfer
        MOVI2   r0, 0
        LDR3    r1, r12, 8              ; CTRL: bit 17, CRCERR
        MOVI2   r7, 17
        LSR2    r1, r7
        CMPI2   r1, 0
        B       EQ, @r
        MOVI2   r0, 2
@r:     RET

; sd_wdata: 512 bytes from r10 on (it moves on) to the card, the token r8 before them,
; their CRC16 behind, and until it has them. r0 = 0, 1: refused, or 2: it got them with a
; wrong CRC. The CRC is worked out while a word is on its way (64 ticks), so it takes no
; time. Uses r0 .. r7. sd_busy only waits until the card is no longer busy (MISO 0): up
; to 1 s.
sd_wdata:
        MOVI2   r1, -1
        CALL    sd_xfer
        MOV2    r1, r8                  ; the data token
        CALL    sd_xfer
        LDA     r2, C16_TAB
        MOVI2   r3, 24
        MOVI2   r4, 23
        MOVI2   r5, 8
        MOVI2   r6, 0                   ; the CRC, its high byte in bits 7 .. 0
        MOVI2   r7, 127
@w:     LDR     r1, r10                 ; 128 words (DATA32LE: the bytes in order)
        STR3    r1, r12, 12
        INCWR   r10
        XOR2    r6, r1
        LSL3    r0, r6, r3              ; a byte: its place in the table
        LSR2    r0, r4
        LDRH3   r0, r2, r0
        LSR2    r6, r5
        XOR2    r6, r0
        LSL3    r0, r6, r3              ; the second
        LSR2    r0, r4
        LDRH3   r0, r2, r0
        LSR2    r6, r5
        XOR2    r6, r0
        LSL3    r0, r6, r3              ; the third
        LSR2    r0, r4
        LDRH3   r0, r2, r0
        LSR2    r6, r5
        XOR2    r6, r0
        LSL3    r0, r6, r3              ; the last
        LSR2    r0, r4
        LDRH3   r0, r2, r0
        LSR2    r6, r5
        XOR2    r6, r0
        NEXT    r7, @w
        MOV2    r1, r6                  ; the CRC, the high byte first
        CALL    sd_xfer
        LSR3    r1, r6, r5
        CALL    sd_xfer
        MOVI2   r7, 16                  ; the data response: xxx0 0101 = accepted,
@resp:  MOVI2   r1, -1                  ; 1011 a wrong CRC, 1101 not written
        CALL    sd_xfer
        MOVI2   r2, $1F
        AND2    r2, r1
        CMPI2   r2, $1F
        B       NE, @got
        DECR    r7
        B       NE, @resp
@bad:   MOVI2   r0, 1
        RET
@crc:   MOVI2   r0, 2
        RET
@got:   CMPI2   r2, $0B
        B       EQ, @crc
        CMPI2   r2, 5
        B       NE, @bad
sd_busy:
        LDA     r7, 5000000
@busy:  MOVI2   r1, -1
        CALL    sd_xfer
        CMPI2   r1, 0
        B       NE, @done
        DECR    r7
        B       NE, @busy
        MOVI2   r0, 1
        RET
@done:  MOVI2   r0, 0
        RET

; sd_reads: r18 blocks (1 or more) of the card from r9 on to r10 on, in one command
; (CMD18): much faster than one by one. sd_read: one block (CMD17). sd_writes: r18 blocks
; from r10 on to the card's from r9 on (CMD25), sd_write one (CMD24). r10 word aligned.
; When the CRC of a block is wrong (sd_rdata; the card's answer in sd_wdata or to a
; command) all of it is done again, 3 times in all; then r0 = 1, as for any error.
; SD-ERRORS counts them. Uses r0 .. r12, r18.
sd_read:
        MOVI2   r18, 1
        MOVI2   r0, 17
        B       A, sd_tries
sd_write:
        MOVI2   r18, 1
        MOVI2   r0, 24
        B       A, sd_tries
sd_writes:
        MOVI2   r0, 25
        B       A, sd_tries
sd_reads:
        MOVI2   r0, 18
sd_tries:
        LDA     r1, SD_RD
        STR3    r0, r1, RD_CMD
        STR3    r9, r1, RD_LBA
        STR3    r10, r1, RD_TO
        STR3    r18, r1, RD_N
        MOVI2   r2, 3
        STR3    r2, r1, RD_TRIES
@try:   CALL    sd_blocks
        CMPI2   r0, 2
        B       NE, @r
        LDA     r1, SD_RD               ; a wrong CRC
        LDR3    r2, r1, RD_ERRS
        INCR    r2
        STR3    r2, r1, RD_ERRS
        LDR3    r9, r1, RD_LBA
        LDR3    r10, r1, RD_TO
        LDR3    r18, r1, RD_N
        LDR3    r2, r1, RD_TRIES
        DECR    r2
        STR3    r2, r1, RD_TRIES
        CMPI2   r2, 0
        B       NE, @try
        MOVI2   r0, 1
@r:     RET

; sd_blocks: one try of it. r0 = 0, 1 (the card failed) or 2 (a wrong CRC)
sd_blocks:
        CALL    sd_select
        CMPI2   r0, 0
        B       NE, @r
        LDA     r1, SD_RD
        LDR3    r1, r1, RD_CMD
        CMPI2   r1, 24
        B       HS, sd_wblocks
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_refused
@b:     CALL    sd_rdata
        CMPI2   r0, 0
        B       NE, sd_wrong
        DECR    r18
        B       NE, @b
        LDA     r1, SD_RD
        LDR3    r1, r1, RD_CMD
        CMPI2   r1, 17
        B       EQ, @end
        MOVI2   r1, 12                  ; CMD12: enough. A byte of rubbish, the
        MOVI2   r2, 0                   ; answer, then busy
        CALL    sd_send
        MOVI2   r1, -1
        CALL    sd_xfer
        CALL    sd_answer
        CALL    sd_busy
        CMPI2   r0, 0
        B       NE, sd_fail
@end:   CALL    sd_close
        MOVI2   r0, 0
@r:     RET

; sd_refused: a command was answered with r1, not 0. sd_wrong: r0 = 1 or 2, as sd_rdata's.
; Both close the card, as sd_fail; r0 = 2 after a wrong CRC, else 1
sd_refused:
        MOVI2   r0, 2
        CMPI2   r1, 8                   ; the command came with a wrong CRC
        B       EQ, sd_wrong
        B       A, sd_fail
sd_wrong:
        CMPI2   r0, 2
        B       NE, sd_fail
        CALL    sd_fail                 ; it starts anew for the next try
        MOVI2   r0, 2
        RET

; sd_wblocks: sd_blocks for CMD24 and CMD25 (r1). CMD25: ACMD23 before it says how many,
; the card erases them together; after it CMD13: did all of it get there?
sd_wblocks:
        CMPI2   r1, 24
        B       NE, @many
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_refused
        MOVI2   r8, -2                  ; the data token $FE
        CALL    sd_wdata
        CMPI2   r0, 0
        B       NE, sd_wrong
        CALL    sd_close
        MOVI2   r0, 0
        RET
@many:  MOVI2   r1, 55
        MOVI2   r2, 0
        CALL    sd_cmd
        MOVI2   r1, 23
        MOV2    r2, r18
        CALL    sd_cmd                  ; (a card that does not know it: no matter)
        CALL    sd_addr
        MOVI2   r1, 25
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_refused
@b:     MOVI2   r8, -4                  ; the token $FC before each block
        CALL    sd_wdata
        CMPI2   r0, 0
        B       NE, @no
        DECR    r18
        B       NE, @b
        CALL    @stop
        B       A, sd_check
@no:    CMPI2   r0, 2
        B       NE, sd_fail
        CALL    @stop                   ; a wrong CRC: no more blocks, and let the card
        CALL    sd_busy                 ; finish the ones before
        MOVI2   r0, 2
        B       A, sd_wrong
@stop:  MOVI2   r1, -3                  ; $FD: that was the last
        CALL    sd_xfer
        MOVI2   r1, -1
        B       A, sd_xfer

sd_check:                               ; wait, then CMD13: the status, two bytes 0
        CALL    sd_busy
        CMPI2   r0, 0
        B       NE, sd_fail
        MOVI2   r1, 13
        MOVI2   r2, 0
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_fail
        MOVI2   r1, -1
        CALL    sd_xfer
        CMPI2   r1, 0
        B       NE, sd_fail
        CALL    sd_close
        MOVI2   r0, 0
sd_ret: RET

; sd_erase: the card's r18 blocks (1 or more) from r9 on hold nothing any more (CMD32,
; CMD33, CMD38): the card can prepare them for the next write. Uses r0 .. r12, r18.
sd_erase:
        CALL    sd_select
        CMPI2   r0, 0
        B       NE, sd_ret
        MOVI2   r1, 32                  ; the first
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_fail
        ADD2    r9, r18
        DECR    r9
        CALL    sd_addr
        MOVI2   r1, 33                  ; the last
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_fail
        MOVI2   r1, 38
        MOVI2   r2, 0
        CALL    sd_cmd
        CMPI2   r1, 0
        B       NE, sd_fail
        B       A, sd_check

; ================================================================ the block buffers
; NBUF buffers of 4 KB (BUFS), each with its block number (-1: none) and whether it
; was changed (BTAB). FORTH's block u is the card's blocks BLK_LBA + 8u .. + 7.

; buf_ptrs: buffer r16: r14 = its data, r15 = its entry in BTAB. Uses r1.
buf_ptrs:
        MOVI2   r1, 12
        LSL3    r14, r16, r1
        LDA     r1, BUFS
        ADD2    r14, r1
        MOVI2   r1, 3
        LSL3    r15, r16, r1
        LDA     r1, BTAB
        ADD2    r15, r1
        RET

; buf_save: buffer r16 back onto the card, if it was changed. r0 = 0, or not if the
; card failed. Uses r0 .. r15, r18.
buf_save:
        CALL    buf_ptrs
        LDR3    r1, r15, 4              ; changed (bit 0)?
        MOVI2   r2, 1
        AND2    r1, r2
        MOVI2   r0, 0
        B       EQ, @r
        LDR     r1, r14                 ; a source block (or a directory block):
        LDA     r2, SRC_MAGIC           ; its version + 1, its CRC
        CMP2    r1, r2
        B       EQ, @stamp
        LDA     r2, DIR_MAGIC
        CMP2    r1, r2
        B       NE, @write
@stamp: LDR3    r3, r30, G_DAYS         ; last modified: now, DAYS * 86400 + CLOCK
        DUP                             ; (T, S kept: what is pushed is popped)
        MOVR    T, r3
        DUP
        LDR3    T, r30, G_DAY
        MUL                             ; T = the low cell of DAYS * 86400
        NIP
        MOVR    r2, T
        DROP
        LDR3    r1, r30, G_CLOCK
        LDR3    r4, r30, G_DAYS         ; midnight came between: again
        CMP2    r3, r4
        B       NE, @stamp
        ADD2    r2, r1
        STR3    r2, r14, SRC_TIME
        LDR3    r1, r14, SRC_VERSION
        INCR    r1
        STR3    r1, r14, SRC_VERSION
        MOV2    r2, r14
        ADDI2   r2, SRC_HEAD
        LDA     r3, SRC_COLS * SRC_ROWS
        CALL    crc32
        STR3    r1, r14, SRC_CRC
@write: LDR     r9, r15                 ; its 8 blocks on the card
        MOVI2   r1, BLK_SHIFT
        LSL2    r9, r1
        LDA     r1, BLK_LBA
        ADD2    r9, r1
        MOV2    r10, r14
        MOVI2   r18, 1 << BLK_SHIFT
        CALL    sd_writes               ; in one go
        CMPI2   r0, 0
        B       NE, @r
        MOVI2   r1, 0
        STR3    r1, r15, 4              ; saved
@r:     RET

; block_get: block r0 in a buffer (read from the card if r20 != 0); r14 = its data,
; r0 = 0, or the THROW code (-35 no such block on the card, -33 read, -34 write).
; Uses r0 .. r20.
block_get:
        MOV2    r17, r0
        LDR3    r1, r30, G_SDBLKS       ; the card's capacity: started already?
        CMPI2   r1, 0
        B       NE, @known
        CALL    sd_start
        CMPI2   r0, 0
        B       NE, @rerr
        LDR3    r1, r30, G_SDBLKS
@known: MOVI2   r3, 32 - BLK_SHIFT      ; block u on the card at all?
        LSR3    r2, r17, r3
        CMPI2   r2, 0
        B       NE, @range
        MOVI2   r3, BLK_SHIFT
        LSL3    r2, r17, r3
        LDA     r3, BLK_LBA + (1 << BLK_SHIFT) - 1
        ADD2    r2, r3
        CMP2    r2, r1
        B       HS, @range
        LDA     r2, BTAB                ; in a buffer already?
        MOVI2   r16, 0
@find:  LDR     r3, r2
        CMP2    r3, r17
        B       EQ, @have
        ADDI2   r2, 8
        INCR    r16
        CMPI2   r16, NBUF
        B       LO, @find
        MOVI2   r19, NBUF - 1           ; no: the next buffer in turn that no
@turn:  LDR3    r16, r30, G_BNEXT       ; LOAD reads (PINS 0)
        MOV2    r1, r16
        INCR    r1
        MOVI2   r2, NBUF - 1
        AND2    r1, r2
        STR3    r1, r30, G_BNEXT
        CALL    pin_ptr
        LDR     r2, r1
        CMPI2   r2, 0
        B       EQ, @free
        NEXT    r19, @turn
        LDA     r0, -275                ; all of them: LOADs nested too deep
        RET
@free:  CALL    buf_save                ; its block first back to the card
        CMPI2   r0, 0
        B       NE, @werr
        MOVI2   r1, -1
        STR     r1, r15
        CMPI2   r20, 0
        B       EQ, @mine
        MOV2    r9, r17                 ; read it: 8 blocks of the card
        MOVI2   r1, BLK_SHIFT
        LSL2    r9, r1
        LDA     r1, BLK_LBA
        ADD2    r9, r1
        MOV2    r10, r14
        MOVI2   r18, 1 << BLK_SHIFT
        CALL    sd_reads                ; in one go
        CMPI2   r0, 0
        B       NE, @rerr
        LDR     r1, r14                 ; a source block (or a directory block):
        LDA     r2, SRC_MAGIC           ; is its text as written?
        CMP2    r1, r2
        B       EQ, @crc
        LDA     r2, DIR_MAGIC
        CMP2    r1, r2
        B       NE, @mine
@crc:
        LDR3    r1, r14, SRC_VERSION
        CMPI2   r1, 0
        B       EQ, @mine               ; never written by FORTH: no CRC
        MOV2    r2, r14
        ADDI2   r2, SRC_HEAD
        LDA     r3, SRC_COLS * SRC_ROWS
        CALL    crc32
        LDR3    r2, r14, SRC_CRC
        CMP2    r1, r2
        B       EQ, @mine
        MOVI2   r1, 2                   ; damaged: LOAD and LIST refuse it
        STR3    r1, r15, 4
@mine:  STR     r17, r15                ; the buffer holds block u now
@have:  CALL    buf_ptrs
        STR3    r16, r30, G_BCUR
        MOVI2   r0, 0
        RET
@range: MOVI2   r0, -35
        RET
@rerr:  MOVI2   r0, -33
        RET
@werr:  MOVI2   r0, -34
        RET

; pin_ptr: r1 = buffer r16's entry in PINS (the LOADs reading its text: while it is
; not 0, block_get does not take the buffer for another block). Uses r1, r2.
pin_ptr:
        MOVI2   r1, 2
        LSL3    r2, r16, r1
        LDA     r1, PINS
        ADD2    r1, r2
        RET

; pins_clear: no buffer pinned (COLD; QUIT before each line: no LOAD runs then, one
; an error ended left its pin). Uses r1, r2.
pins_clear:
        LDA     r1, PINS
        MOVI2   r2, 0
        .rept   NBUF
        STR     r2, r1
        ADDI2   r1, 4
        .endr
        RET

; empty_bufs: no block in any buffer. Uses r0 .. r2.
empty_bufs:
        LDA     r1, BTAB
        MOVI2   r2, -1
        MOVI2   r0, 0
        .rept   NBUF
        STR     r2, r1
        STR3    r0, r1, 4
        ADDI2   r1, 8
        .endr
        RET

; ================================================================ the compiler's helpers
; Leaf routines on HERE (U_DP); they keep what they are given in r6 .. r12 unless
; said otherwise.

; c_ins: lays down one instruction, whichever it is. Its 4-byte buffer is r4, the first byte
; (the opcode) in bits 7..0; bits 7..6 give its length, what is above it does not matter.
; When it would cross the end of the 16-byte line (the line rule, ../cpu/isa.md):
;   - its bytes past the end are all 0: they are left out. Fetch reads them as 0 and
;     goes on at the start of the next line;
;   - else a SKIP ($3C) and 0s up to the line's end first.
; r0 = HERE after. Uses r1 .. r4.
c_ins:  CALL    c_fit
        CMPI2   r1, 0
        B       NE, @put
        CALL    c_line
        CALL    c_fit                   ; at the start of a line: all of it
@put:   MOVI2   r2, 8
@l:     STRB    r4, r0
        INCR    r0
        LSR2    r4, r2
        DECR    r1
        B       NE, @l
        STR3    r0, r31, U_DP
        RET

; c_fit: r1 = how many bytes of the instruction r4 go to HERE: its length, or fewer (up
; to the end of the line, the others are 0), or 0: it does not fit there. r4 = its
; bytes, 0s above them; r0 = HERE. Uses r2, r3.
c_fit:  LDR3    r0, r31, U_DP
        MOVI2   r2, 6
        LSR3    r1, r4, r2
        MOVI2   r2, 3
        AND2    r1, r2                  ; its length - 1
        SUB3    r3, r2, r1
        LSL2    r3, r2                  ; 8 * (4 - its length): the bits above it
        LSL2    r4, r3
        LSR2    r4, r3
        INCR    r1
        MOVI2   r2, 15
        AND3    r3, r0, r2
        MOVI2   r2, 16
        SUB2    r2, r3                  ; the bytes left in the line
        CMP2    r1, r2
        B       LS, @ret
        MOV2    r1, r2
        MOVI2   r3, 3
        LSL2    r2, r3
        LSR3    r3, r4, r2              ; the bytes past its end
        CMPI2   r3, 0
        B       EQ, @ret
        MOVI2   r1, 0
@ret:   RET

; c_op: c_ins of the instruction with the opcode byte r3 (its low 8 bits) and the bytes
; after it in r4 (bits 7..0: byte 1). r0 = HERE after. Uses r1 .. r4.
c_op:   MOVI2   r2, 8
        LSL2    r4, r2
        MOVI2   r2, 24
        LSL2    r3, r2
        LSR2    r3, r2
        OR2     r4, r3
        B       A, c_ins

; c_line: a SKIP and 0s up to the end of the line (HERE not at its start). r0 = HERE
; after. Uses r2, r3.
c_line: LDR3    r0, r31, U_DP
        MOVI2   r3, OP_SKIP
@pad:   STRB    r3, r0
        INCR    r0
        MOVI2   r3, 0                   ; the rest 0 (never fetched)
        MOVI2   r2, 15
        AND3    r2, r0, r2
        B       NE, @pad
        STR3    r0, r31, U_DP
        RET

; c_room: room for all r1 bytes of a branch or a call, before its offset is worked out
; (that is from the next instruction, so it depends on where the instruction is). A
; branch back is never cut off (its last byte is not 0), one forward goes nowhere yet
; (c_resolve fills it in). r0 = HERE after. Uses r2, r3.
c_room: LDR3    r0, r31, U_DP
        MOVI2   r2, 15
        AND3    r2, r0, r2
        ADD2    r2, r1
        CMPI2   r2, 16
        B       HI, c_line
        RET

; c_copy: the r7 bytes of code at r6 copied to HERE, an instruction at a time, each
; through c_ins: one cut off by the end of its line in the original gets its 0s back
; where the copy has room for them, and the other way round. A SKIP and the padding
; after it are left out. r9 = the opcode of the last one. Uses r0 .. r4, r6, r7, r9, r11.
c_copy: CMPI2   r7, 0
        B       LE, @ret
@i:     LDRB    r9, r6                  ; the opcode byte: its length in bits 7..6
        MOVI2   r2, 15
        AND3    r2, r6, r2
        MOVI2   r11, 16
        SUB2    r11, r2                 ; the bytes to the end of the source's line
        CMPI2   r9, OP_SKIP
        B       EQ, @next               ; a SKIP: on to the next line
        MOVI2   r2, 6
        LSR3    r1, r9, r2
        INCR    r1
        CMP2    r11, r1
        B       LS, @some
        MOV2    r11, r1
@some:  MOVI2   r4, 0                   ; r11: the bytes that are there, into r4
        ADD3    r1, r6, r11
@b:     DECR    r1
        MOVI2   r2, 8
        LSL2    r4, r2
        LDRB    r2, r1
        OR2     r4, r2
        CMP2    r1, r6
        B       NE, @b
        CALL    c_ins
@next:  ADD2    r6, r11
        SUB2    r7, r11
        B       GT, @i
@ret:   RET

; c_lit: code that pushes r6: DUP and the shortest LIT (LIT24 and LITH for 32 bits); no
; DUP if a pop right before it cancels it (p_pop). Remembers it for the peephole
; (P_LITAT, P_LITEND, P_LITVAL, P_LITOP, P_LITXT = 0). Uses r0 .. r5, r7.
c_lit:  LDA     r5, PEEP
        CALL    p_pop
        CMPI2   r7, 0
        B       NE, @lit
        MOVI2   r4, $02                 ; DUP
        CALL    c_ins
@lit:   MOVI2   r0, 0
        STR3    r0, r5, P_LITXT
        STR3    r6, r5, P_LITVAL
        CALL    c_litv
        LDR3    r0, r31, U_DP
        STR3    r0, r5, P_LITEND
        RET

; p_pop: a push comes next, a DUP whose T is overwritten at once. Is the last thing
; compiled a pop of S (P_POPEND = HERE, and no branch goes to HERE)? The DUP would push
; back the very word it pops: the pop is taken back, and what leaves S as the two would
; is laid down instead (DROP: nothing; NIP: MOVR S, T; ADD: ADD2 S, T; SUB, AND, OR, XOR
; the same). r7 = 1 then (no DUP wanted), else 0. P_LITAT = where the push starts,
; P_LITOP = the pop taken back (0: none). r5 = PEEP. Uses r0 .. r4, r7.
p_pop:  MOVI2   r7, 0
        LDR3    r0, r31, U_DP
        STR3    r0, r5, P_LITAT
        STR3    r7, r5, P_LITOP
        LDR3    r2, r5, P_POPEND
        CMP2    r2, r0
        B       NE, @ret
        STR3    r7, r5, P_POPEND        ; used up
        LDR3    r2, r30, G_LABEL
        CMP2    r2, r0
        B       EQ, @ret
        DECR    r0                      ; the pop: 1 byte, so right before HERE
        STR3    r0, r31, U_DP
        STR3    r0, r5, P_LITAT
        LDR3    r7, r5, P_POPOP
        STR3    r7, r5, P_LITOP
        CMPI2   r7, $03                 ; DROP: S stays as it is
        B       EQ, @yes
        CMPI2   r7, $07
        B       EQ, @nip
        MOV2    r3, r7                  ; $10 ADD, $12 SUB: $90 ADD2, $92 SUB2
        ADDI2   r3, -128
        CMPI2   r7, $18                 ; $18 AND, $19 OR, $1A XOR: $94 AND2 .. $96 XOR2
        B       LT, @op2
        ADDI2   r3, -4
@op2:   LDA     r4, $2021               ; S, T
        CALL    c_op
        B       A, @yes
@nip:   MOVI2   r3, $4C                 ; MOVR S, T
        MOVI2   r4, $21
        CALL    c_op
@yes:   MOVI2   r7, 1
@ret:   RET

; c_litv: the shortest LIT of r6 (T = r6, nothing pushed). Uses r0 .. r4, r7.
c_litv: MOV2    r4, r6
        MOVI2   r3, $40                 ; LIT8
        MOVI2   r2, 24                  ; 8 bits?
        LSL3    r7, r6, r2
        ASR2    r7, r2
        CMP2    r7, r6
        B       EQ, c_op
        MOVI2   r3, -128                ; $80 LIT16
        MOVI2   r2, 16
        LSL3    r7, r6, r2
        ASR2    r7, r2
        CMP2    r7, r6
        B       EQ, c_op
        MOVI2   r3, -64                 ; $C0 LIT24
        MOVI2   r2, 8
        LSL3    r7, r6, r2
        ASR2    r7, r2
        CMP2    r7, r6
        B       EQ, c_op
        CALL    c_op                    ; 32 bits: LIT24, and LITH the top byte
        MOVI2   r2, 24
        LSR3    r4, r6, r2
        MOVI2   r3, $45
        B       A, c_op

; c_call: a call of r6: JSRS, JSR or JSRL, the shortest that reaches. Remembers it for
; ; (G_CALLAT, G_CALLEND, G_CALLXT). Uses r0 .. r4, r7.
c_call: STR3    r6, r30, G_CALLXT
        LDR3    r0, r31, U_DP
        SUB3    r7, r6, r0              ; how far, roughly
        MOVI2   r2, 6
        ASR2    r7, r2                  ; within +-64 bytes: JSRS
        CMPI2   r7, 0
        B       EQ, @s
        CMPI2   r7, -1
        B       EQ, @s
        SUB3    r7, r6, r0
        MOVI2   r2, 14
        ASR2    r7, r2                  ; within +-16 KB: JSR
        CMPI2   r7, 0
        B       EQ, @m
        CMPI2   r7, -1
        B       EQ, @m
        MOVI2   r1, 4                   ; JSRL
        CALL    c_room
        SUB3    r4, r6, r0
        ADDI2   r4, -4
        MOVI2   r3, -62                 ; $C2
        B       A, @end
@m:     MOVI2   r1, 3                   ; JSR
        CALL    c_room
        SUB3    r4, r6, r0
        ADDI2   r4, -3
        MOVI2   r3, -126                ; $82
        B       A, @end
@s:     MOVI2   r1, 2                   ; JSRS
        CALL    c_room
        SUB3    r4, r6, r0
        ADDI2   r4, -2
        MOVI2   r3, $42
@end:   STR3    r0, r30, G_CALLAT
        CALL    c_op
        STR3    r0, r30, G_CALLEND
        RET

; c_cbrl: CBRL with the condition r8 (0 .. 15) to r6. Uses r0 .. r4, r9.
c_cbrl: MOVI2   r1, 4
        CALL    c_room
        SUB3    r9, r6, r0              ; the offset from the next instruction
        ADDI2   r9, -4
        MOVI2   r2, 4
        ASR3    r4, r9, r2              ; its bits 19..4: bytes 2, 3
        MOVI2   r2, 8
        LSL2    r4, r2
        MOVI2   r2, 4
        LSL3    r3, r8, r2              ; byte 1: the condition, its bits 3..0
        OR2     r4, r3
        MOVI2   r2, 15
        AND3    r3, r9, r2
        OR2     r4, r3
        MOVI2   r3, -63                 ; $C1
        B       A, c_op

; c_fwd: a CBRL with the condition r8 that goes nowhere yet: r10 = its address, for
; c_resolve. Uses r0 .. r4, r6, r7, r9.
c_fwd:  MOVI2   r1, 4
        CALL    c_room
        MOV2    r10, r0
        MOV2    r6, r0
        ADDI2   r6, 4
        B       A, c_cbrl

; c_resolve: the CBRL at r10 goes to r6. Uses r2, r4, r9.
c_resolve:
        SUB3    r9, r6, r10
        ADDI2   r9, -4
        LDRB3   r4, r10, 1
        MOVI2   r2, -16
        AND2    r4, r2                  ; its condition
        MOVI2   r2, 15
        AND3    r2, r9, r2
        OR2     r4, r2
        STRB3   r4, r10, 1
        MOVI2   r2, 4
        ASR3    r4, r9, r2
        STRB3   r4, r10, 2
        MOVI2   r2, 12
        ASR3    r4, r9, r2
        STRB3   r4, r10, 3
        RET

; c_label: a branch goes to HERE: no tail call into it, and no peephole across it
c_label:
        LDR3    r0, r31, U_DP
        STR3    r0, r30, G_LABEL
        RET

; c_tail: is the last thing compiled a call, and does no branch go to HERE? Then the
; call becomes a jump (a tail call: JSRx + 1 = JMPx, the same offset) and r5 = 1;
; else r5 = 0. For ; and EXIT. Uses r0, r1, r4.
c_tail: MOVI2   r5, 0
        LDR3    r0, r31, U_DP
        LDR3    r1, r30, G_CALLEND
        CMP2    r0, r1
        B       NE, @ret
        LDR3    r1, r30, G_LABEL
        CMP2    r0, r1
        B       EQ, @ret
        LDR3    r1, r30, G_CALLAT
        CMPI2   r1, 0
        B       EQ, @ret
        LDRB3   r4, r1, 0               ; JSRS / JSR / JSRL ($42 / $82 / $C2)
        ADDI2   r4, 1                   ; -> JMPS / JMP / JMPL ($43 / $83 / $C3)
        STRB3   r4, r1, 0
        MOVI2   r5, 1
        MOVI2   r0, 0                   ; made once
        STR3    r0, r30, G_CALLAT
@ret:   RET

; ---------------------------------------------------------------- the peephole
; COMPILE, asks c_peep first. A literal (c_lit) right before a word of p_ops, with no
; branch to the place between them (G_LABEL), is taken back (HERE = P_LITAT) and the
; two become one instruction (dictionary.md):
;   n +   INC, DEC, INCW, DECW, ADDI2 T, n (8 bits), nothing (0); else
;         MOV2 r13, T  LIT n  ADDR T, r13          n -  as -n +
;   n AND  MOVI2 r13, n  ANDR T, r13 (8 bits), else MOV2 r13, T  LIT n  ANDR T, r13
;         (OR, XOR: ORR, XORR)
;   n LSHIFT  LSLI n (0 .. 31; RSHIFT ARSHIFT LROTATE RROTATE: LSRI ASRI ROLI RORI)
;   n *   LSLI k when n = 2^k
;   n =   CMPI2 T, n  SET EQ (8 bits; <> < > U< U> the same, their condition)
; r13 is free there: every word may use r0 .. r29. A comparison (= <> < > U< U> 0= 0<>
; 0<) is remembered (P_CMPAT ...): IF, WHILE, UNTIL right after it (c_cond) test its
; flags instead of a flag. The records are cleared whenever code is taken back, and by
; : (w_header), :NONAME and ;.

K_ADD   = 1                             ; p_ops' kinds
K_SUB   = 2
K_LOGIC = 3                             ; arg: the template (ANDR / ORR / XORR T, r13)
K_SHIFT = 4                             ; arg: the SHI op (bits 7..5 of byte 1)
K_MUL   = 5
K_CMP   = 6                             ; arg: the condition (true)
K_ZCMP  = 7                             ; with 0: arg the condition of CMPI2 T, 0

        .align  4
p_ops:  .word   w_plus, K_ADD, 0        ; the xt, the kind, its arg
        .word   w_minus, K_SUB, 0
        .word   w_and, K_LOGIC, t_andr
        .word   w_or, K_LOGIC, t_orr
        .word   w_xor, K_LOGIC, t_xorr
        .word   w_lshift, K_SHIFT, $00
        .word   w_rshift, K_SHIFT, $20
        .word   w_arshift, K_SHIFT, $40
        .word   w_lrotate, K_SHIFT, $60
        .word   w_rrotate, K_SHIFT, $80
        .word   w_star, K_MUL, 0
        .word   w_equal, K_CMP, $0      ; EQ
        .word   w_nequal, K_CMP, $1     ; NE
        .word   w_less, K_CMP, $B       ; LT
        .word   w_greater, K_CMP, $C    ; GT
        .word   w_uless, K_CMP, $3      ; LO
        .word   w_ugreater, K_CMP, $8   ; HI
        .word   w_zequal, K_ZCMP, $0    ; EQ
        .word   w_znequal, K_ZCMP, $1   ; NE
        .word   w_zless, K_ZCMP, $B     ; LT
        .word   0

; templates of the peephole (copied, never run here); each group in one line
        .align  16
t_cmpi: CMPI2   T, 0                    ; byte 2: n
t_addi: ADDI2   T, 0                    ; byte 2: n
t_shi:  LSLI    0                       ; byte 1: the op and n
t_mov13:
        MOV2    r13, T
t_movi13:
        MOVI2   r13, 0                  ; byte 2: n
        .align  16
t_andr: ANDR    T, r13
t_orr:  ORR     T, r13
t_xorr: XORR    T, r13
t_addr: ADDR    T, r13
t_decw: DECW
t_cmp2: CMP                             ; a comparison of S and T before IF
        DROP
        DROP
t_cmp2_end:

; p_back: the literal (or the push, P_LITXT) taken back: HERE = P_LITAT, and the pop it
; cancelled (P_LITOP) is there again (r12 = PEEP); no records. Uses r0 .. r4.
p_back: LDR3    r0, r12, P_LITAT
        STR3    r0, r31, U_DP
        LDR3    r4, r12, P_LITOP
        CMPI2   r4, 0
        B       EQ, p_clear
        CALL    c_ins
p_clear:
        MOVI2   r0, 0
        STR3    r0, r12, P_LITEND
        STR3    r0, r12, P_CMPEND
        STR3    r0, r12, P_POPEND
        RET

; ---------------------------------------------------------------- pops and pushes
; Pairs of words that become one instruction: the word before, this one, the code, its
; bytes. The first one's push is taken back (p_back).
        .align  4
p_pairs:
        .word   w_over, w_plus, t_oadd, 3
        .word   w_over, w_minus, t_osub, 3
        .word   w_over, w_and, t_oand, 3
        .word   w_over, w_or, t_oor, 3
        .word   w_over, w_xor, t_oxor, 3
        .word   w_dup, w_tor, t_push, 1
        .word   w_rfrom, w_drop, t_rdrop, 1
        .word   0

        .align  16
t_oadd: ADD2    T, S                    ; OVER +  ( a b -- a a+b ): S stays
t_osub: SUB2    T, S                    ; OVER -  ( a b -- a b-a )
t_oand: AND2    T, S
t_oor:  OR2     T, S
t_oxor: XOR2    T, S
        .align  16
t_push: PUSH                            ; DUP >R
t_rdrop:
        RDROP                           ; R> DROP
t_dup:  MOVR    T, S                    ; a DUP after a pop: S is T's copy already

; peep_init: PEEP_TAB, a byte for each of the 256 places bits 11..4 of an xt say: bit 0,
; one of p_ops is there; bit 1, the second word of one of p_pairs. Most words have neither,
; so COMPILE, need not go through the two lists. Uses r0 .. r6.
peep_init:
        LDA     r0, PEEP_TAB
        MOVI2   r1, 0
        MOVI2   r2, 63                  ; 64 words
@z:     STR     r1, r0
        INCWR   r0
        NEXT    r2, @z
        LDA     r3, p_ops
        MOVI2   r4, 1
@o:     LDR     r6, r3
        CMPI2   r6, 0
        B       EQ, @pairs
        CALL    p_maybe
        OR2     r1, r4
        STRB    r1, r2
        ADDI2   r3, 12
        B       A, @o
@pairs: LDA     r3, p_pairs
        MOVI2   r4, 2
@p:     LDR     r6, r3
        CMPI2   r6, 0
        B       EQ, @ret
        LDR3    r6, r3, 4
        CALL    p_maybe
        OR2     r1, r4
        STRB    r1, r2
        ADDI2   r3, 16
        B       A, @p
@ret:   RET

; p_maybe: r1 = the byte of PEEP_TAB for the xt r6, r2 = its address. Uses nothing else.
p_maybe:
        MOVI2   r2, 20
        LSL3    r1, r6, r2
        MOVI2   r2, 24
        LSR2    r1, r2
        LDA     r2, PEEP_TAB
        ADD2    r2, r1
        LDRB    r1, r2
        RET

; c_pair: r6 = the xt of the word to compile. Does it make a pair of p_pairs with the
; word right before it (P_LITEND = HERE, no branch to HERE)? Then one instruction for
; both and r5 = 1; else r5 = 0, r6 kept. Uses r0 .. r5, r7, r9, r11, r12.
c_pair: MOVI2   r5, 0
        CALL    p_maybe
        MOVI2   r2, 2
        AND2    r1, r2
        B       EQ, @ret                ; never the second word of a pair
        LDA     r12, PEEP
        LDR3    r0, r31, U_DP
        LDR3    r2, r12, P_LITEND
        CMP2    r2, r0
        B       NE, @ret
        LDR3    r2, r30, G_LABEL
        CMP2    r2, r0
        B       EQ, @ret
        LDR3    r3, r12, P_LITXT        ; the word before (0: a literal, not here)
        CMPI2   r3, 0
        B       EQ, @ret
        LDA     r1, p_pairs
@l:     LDR     r2, r1
        CMPI2   r2, 0
        B       EQ, @ret
        CMP2    r2, r3
        B       NE, @next
        LDR3    r2, r1, 4
        CMP2    r2, r6
        B       EQ, @found
@next:  ADDI2   r1, 16
        B       A, @l
@found: LDR3    r6, r1, 8
        LDR3    r7, r1, 12
        CALL    p_back
        CALL    c_copy
        MOVI2   r5, 1
@ret:   RET

; ---------------------------------------------------------------- short words inlined
; t_inl: the opcodes a colon word may have to be inlined (c_plain), a byte each: bit 0,
; it may; bits 1, 2, 3: its byte 1, 2, 3 names a register. Not: calls, jumps, RET, and
; what works on the return stack (the copy has no return address of its own there).
t_inl:
        .byte   1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1   ; $00
        .byte   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0   ; $10
        .byte   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1   ; $20
        .byte   0, 0, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $30
        .byte   1, 0, 0, 0, 3, 1, 0, 1, 0, 0, 0, 1, 3, 0, 0, 0   ; $40
        .byte   3, 3, 3, 3, 3, 3, 3, 3, 0, 0, 0, 0, 0, 0, 0, 0   ; $50
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $60
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $70
        .byte   1, 0, 0, 0, 7, 7, 0, 1, 0, 7, 3, 3, 7, 0, 0, 0   ; $80
        .byte   7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 0, 0, 0   ; $90
        .byte   7, 7, 7, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $A0
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $B0
        .byte   1, 0, 0, 0, 7, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $C0
        .byte   15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 0, 0, 0   ; $D0
        .byte   15, 15, 15, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $E0
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; $F0
        .align  4

; c_plain: r5 = 1 if the r7 bytes of code at r6 may be copied into a caller: only opcodes
; of t_inl, and no register among R, RSP, iRSP, FP, PC; else 0. r6, r7 kept.
; Uses r0 .. r5, r8, r9.
c_plain:
        MOV2    r8, r6
        ADD3    r9, r6, r7              ; the end
@i:     CMP2    r8, r9
        B       HS, @yes
        LDRB    r3, r8                  ; the opcode
        LDA     r1, t_inl
        LDRB3   r4, r1, r3
        CMPI2   r4, 0
        B       EQ, @no
        CMPI2   r3, 127                 ; MOVI2 ($8C, byte 1 bit 7): byte 2 is a constant
        B       LS, @size
        ADDI2   r3, -128
        CMPI2   r3, $0C
        B       NE, @size
        LDRSB3  r0, r8, 1
        CMPI2   r0, 0
        B       GE, @size
        MOVI2   r4, 3
@size:  LDRB    r3, r8
        MOVI2   r0, 6
        LSR2    r3, r0                  ; its length - 1 ...
        INCR    r8
        MOVI2   r5, 1
@b:     LSR2    r4, r5                  ; ... and its bytes
        CMPI2   r3, 0
        B       EQ, @i
        AND3    r0, r4, r5
        B       EQ, @next
        LDRB    r0, r8
        MOVI2   r2, 63
        AND2    r0, r2
        CMPI2   r0, $22                 ; R
        B       EQ, @no
        CMPI2   r0, $26                 ; FP
        B       EQ, @no
        CMPI2   r0, $27                 ; PC
        B       EQ, @no
        CMPI2   r0, $32                 ; RSP
        B       EQ, @no
        CMPI2   r0, $3A                 ; iRSP
        B       EQ, @no
@next:  INCR    r8
        DECR    r3
        B       A, @b
@yes:   MOVI2   r5, 1
        RET
@no:    MOVI2   r5, 0
        RET

; c_short: the colon word just compiled (G_LAST .. HERE, before its RET) marked to be
; inlined (INL in its header) if it is short (INLINE-MAX) and c_plain. Not a :NONAME (its
; header cell is 0). Uses r0 .. r9.
c_short:
        LDR3    r6, r30, G_LAST
        LDR3    r7, r31, U_DP
        SUB2    r7, r6                  ; its bytes
        B       LE, @ret
        CMPI2   r7, 15                  ; INL has 4 bits
        B       GT, @ret
        LDA     r1, INLINE_MAX
        LDR     r1, r1
        CMP2    r7, r1
        B       GT, @ret
        LDR3    r1, r6, -4
        CMPI2   r1, 0
        B       EQ, @ret
        CALL    c_plain
        CMPI2   r5, 0
        B       EQ, @ret
        LDR3    r1, r6, -4
        MOVI2   r2, H_INL_SHIFT
        LSL3    r2, r7, r2
        OR2     r1, r2
        STR3    r1, r6, -4
@ret:   RET

; c_inl: an inlined word's code, the r7 bytes at r6 (its xt), copied in (COMPILE,).
;   - It starts with a DUP whose T the next instruction overwrites (DUP itself, R>, R@,
;     I, J, a user variable), right after a pop of S: p_pop, no DUP.
;   - Remembers it (P_LITXT) for c_pair, and that it ends with a pop of S (P_POPEND).
; Only the kernel's primitives and words that are c_plain (every short colon word is):
; an END-INLINE word with a branch is copied as it is. Uses r0 .. r11.
c_inl:  LDA     r1, __BSS_END__
        CMP2    r6, r1
        B       LO, @known
        CALL    c_plain
        CMPI2   r5, 0
        B       EQ, c_copy
@known: LDA     r5, PEEP
        MOV2    r10, r6                 ; the xt
        LDR3    r0, r31, U_DP
        STR3    r0, r5, P_LITAT
        MOVI2   r0, 0
        STR3    r0, r5, P_LITOP
        LDRB    r2, r6
        CMPI2   r2, $02                 ; DUP ...
        B       NE, @copy
        MOV2    r8, r7
        DECR    r8                      ; the bytes after the DUP (0: the word DUP)
        B       EQ, @push
        LDRSB3  r2, r6, 1               ; ... then what? Only these, none reads T:
        LDRB3   r3, r6, 2
        CMPI2   r2, $0B                 ; POP
        B       EQ, @push
        CMPI2   r2, $4C                 ; MOVR T, R
        B       NE, @mov2
        CMPI2   r3, $62
        B       EQ, @push
        B       A, @copy
@mov2:  LDRB3   r4, r6, 3
        CMPI2   r2, -116                ; $8C: MOV2 T, r30 / r31
        B       NE, @ldr3
        CMPI2   r3, $20
        B       NE, @copy
        CMPI2   r4, 30
        B       EQ, @push
        CMPI2   r4, 31
        B       EQ, @push
        B       A, @copy
@ldr3:  CMPI2   r2, -60                 ; $C4: LDR3 T, RSP, n (a word: $A0)
        B       NE, @copy
        ADDI2   r3, -128                ; ($A0 is beyond CMPI2's signed 8 bits)
        CMPI2   r3, $20
        B       NE, @copy
        CMPI2   r4, $72
        B       NE, @copy
@push:  CALL    p_pop
        CMPI2   r7, 0
        B       NE, @short
        MOV2    r7, r8                  ; as it is
        INCR    r7
        B       A, @copy
@short: MOV2    r7, r8                  ; the code after the DUP
        INCR    r6
        CMPI2   r8, 0
        B       NE, @copy
        LDA     r6, t_dup               ; DUP itself: T = S
        MOVI2   r7, 2
@copy:  CALL    c_copy                  ; r9 = the opcode of its last instruction
        LDR3    r0, r31, U_DP
        STR3    r0, r5, P_LITEND
        STR3    r10, r5, P_LITXT
        MOVI2   r1, 0
        CMPI2   r9, $03                 ; DROP
        B       EQ, @pop
        CMPI2   r9, $07                 ; NIP
        B       EQ, @pop
        CMPI2   r9, $10                 ; ADD
        B       EQ, @pop
        CMPI2   r9, $12                 ; SUB
        B       EQ, @pop
        CMPI2   r9, $18                 ; AND, OR, XOR
        B       LT, @end
        CMPI2   r9, $1A
        B       GT, @end
@pop:   MOV2    r1, r0
        STR3    r9, r5, P_POPOP
@end:   STR3    r1, r5, P_POPEND
        RET

; p_tmpl: the template r6, one instruction of r7 bytes (all in one line), with r8 (its
; low 8 bits) as its last byte. r0 = HERE after. Uses r0 .. r4.
p_tmpl: MOVI2   r2, 24
        LSL3    r4, r8, r2
        LSR2    r4, r2
        ADD3    r1, r6, r7
        DECR    r1                      ; the last byte: r8 instead
@b:     DECR    r1
        MOVI2   r2, 8
        LSL2    r4, r2
        LDRB    r2, r1
        OR2     r4, r2
        CMP2    r1, r6
        B       NE, @b
        B       A, c_ins

; c_peep: the peephole for COMPILE, (r6 = the xt). r5 = 0: not done (r6 kept, COMPILE,
; goes on); else done. Uses r0 .. r12. Inside: r7 the kind, r10 its arg, r5 = 1 a
; literal right before, r8 its value, r9 = 1 it fits 8 bits (c_copy takes r9, r11).
c_peep: CALL    p_maybe
        MOVI2   r2, 1
        AND2    r1, r2
        B       EQ, @no                 ; not in p_ops
        LDA     r1, p_ops
@find:  LDR     r2, r1
        CMPI2   r2, 0
        B       EQ, @no
        CMP2    r2, r6
        B       EQ, @found
        ADDI2   r1, 12
        B       A, @find
@no:    MOVI2   r5, 0
        RET
@found: LDR3    r7, r1, 4               ; the kind
        LDR3    r10, r1, 8              ; its arg
        LDA     r12, PEEP
        MOVI2   r5, 0
        MOVI2   r8, 0
        LDR3    r0, r31, U_DP
        LDR3    r2, r12, P_LITEND
        CMP2    r2, r0
        B       NE, @kind
        LDR3    r2, r30, G_LABEL
        CMP2    r2, r0
        B       EQ, @kind
        LDR3    r2, r12, P_LITXT        ; a push of another word
        CMPI2   r2, 0
        B       NE, @kind
        MOVI2   r5, 1
        LDR3    r8, r12, P_LITVAL
@kind:  CALL    p_fits
        AND2    r9, r5
        CMPI2   r7, K_CMP
        B       EQ, @cmp
        CMPI2   r7, K_ZCMP
        B       EQ, @zcmp
        CMPI2   r5, 0                   ; the rest only with a literal
        B       EQ, @no
        CMPI2   r7, K_ADD
        B       EQ, @add
        CMPI2   r7, K_SUB
        B       EQ, @sub
        CMPI2   r7, K_LOGIC
        B       EQ, @logic
        CMPI2   r7, K_SHIFT
        B       EQ, @shift
; n *: a power of 2, 2^k (k 0 .. 30), is LSLI k
        CMPI2   r8, 0
        B       LE, @no
        MOV2    r2, r8
        DECR    r2
        AND2    r2, r8
        B       NE, @no
        MOVI2   r10, 0                  ; the op: LSL
        MOVI2   r3, 1
        MOVI2   r5, 0                   ; r5 = k
@log:   CMPI2   r8, 1
        B       EQ, @shk
        LSR2    r8, r3
        INCR    r5
        B       A, @log
@shk:   MOV2    r8, r5
        B       A, @shift2
@sub:   MOVI2   r2, 0                   ; n - is -n + (mod 2^32: also for $8000_0000)
        SUB3    r8, r2, r8
        CALL    p_fits
@add:   CALL    p_back
        CMPI2   r8, 0
        B       EQ, @done               ; 0 +: nothing
        LDA     r6, w_1plus
        CMPI2   r8, 1
        B       EQ, @one
        LDA     r6, w_1minus
        CMPI2   r8, -1
        B       EQ, @one
        LDA     r6, w_cellplus
        CMPI2   r8, 4
        B       EQ, @one
        LDA     r6, t_decw
        CMPI2   r8, -4
        B       EQ, @one
        CMPI2   r9, 0
        B       EQ, @addw
        LDA     r6, t_addi              ; ADDI2 T, n
        MOVI2   r7, 3
        CALL    p_tmpl
        B       A, @done
@one:   MOVI2   r7, 1
        CALL    c_copy
        B       A, @done
@addw:  LDA     r10, t_addr             ; a wide n: MOV2 r13, T  LIT n  ADDR T, r13
@wide:  LDA     r6, t_mov13
        MOVI2   r7, 3
        CALL    c_copy
        MOV2    r6, r8
        CALL    c_litv
        MOV2    r6, r10
        MOVI2   r7, 2
        CALL    c_copy
        B       A, @done
@logic: CALL    p_back
        CMPI2   r9, 0
        B       EQ, @wide
        LDA     r6, t_movi13            ; MOVI2 r13, n  ANDR T, r13 (ORR, XORR)
        MOVI2   r7, 3
        CALL    p_tmpl
        MOV2    r6, r10
        MOVI2   r7, 2
        CALL    c_copy
        B       A, @done
@shift: MOVI2   r2, 31                  ; 0 .. 31 only (beyond: as the word does)
        CMP2    r8, r2
        B       HI, @no
@shift2:
        CALL    p_back
        LDA     r6, t_shi
        MOVI2   r7, 2
        OR2     r8, r10
        CALL    p_tmpl
        B       A, @done
@cmp:   CMPI2   r9, 0                   ; n =: CMPI2 T, n, then the word's SET
        B       EQ, @cmp2
        CALL    p_back
        LDR3    r0, r31, U_DP
        STR3    r0, r12, P_CMPAT
        MOV2    r5, r6
        LDA     r6, t_cmpi
        MOVI2   r7, 3
        CALL    p_tmpl
        MOV2    r6, r5
        ADDI2   r6, 2                   ; CMP NIP SET cc: the SET
        MOVI2   r7, 2
        CALL    c_copy
        MOVI2   r5, 1
        B       A, @rec
@cmp2:  MOVI2   r5, 0                   ; S and T: the word's code
        MOVI2   r8, 0
        B       A, @at
@zcmp:  MOVI2   r5, 1                   ; 0= 0<> 0<: the word's code, as CMPI2 T, 0
        MOVI2   r8, 0
@at:    LDR3    r0, r31, U_DP
        STR3    r0, r12, P_CMPAT
        LDR3    r7, r6, -4              ; its INL
        MOVI2   r2, H_INL_SHIFT
        LSR2    r7, r2
        MOVI2   r2, 15
        AND2    r7, r2
        CALL    c_copy
@rec:   STR3    r10, r12, P_CMPCC
        STR3    r5, r12, P_CMPN
        STR3    r8, r12, P_CMPV
        LDR3    r0, r31, U_DP
        STR3    r0, r12, P_CMPEND
        MOVI2   r0, 0
        STR3    r0, r12, P_LITEND
@done:  MOVI2   r5, 1
        RET

; p_fits: r9 = 1 if r8 fits 8 bits (signed), else 0. Uses r2.
p_fits: MOVI2   r2, 24
        LSL3    r9, r8, r2
        ASR2    r9, r2
        CMP2    r9, r8
        MOVI2   r9, 0
        B       NE, @r
        MOVI2   r9, 1
@r:     RET

; c_cond: the test of IF, WHILE, UNTIL; r8 = the condition of its branch (taken when
; the flag is 0). A comparison right before it (P_CMPEND = HERE, no branch to HERE) is
; taken back and its flags are tested: CMP DROP DROP, or CMPI2 T, n DROP, and the
; opposite condition. Else CMPI2 T, 0 DROP, EQ. Uses r0 .. r4, r6, r7, r9, r11, r12.
c_cond: LDA     r12, PEEP
        LDR3    r0, r31, U_DP
        LDR3    r2, r12, P_CMPEND
        CMP2    r2, r0
        B       NE, @flag
        LDR3    r2, r30, G_LABEL
        CMP2    r2, r0
        B       EQ, @flag
        LDR3    r0, r12, P_CMPAT
        STR3    r0, r31, U_DP
        CALL    p_clear
        LDR3    r2, r12, P_CMPN
        CMPI2   r2, 0
        B       EQ, @two
        LDR3    r8, r12, P_CMPV
        LDA     r6, t_cmpi
        MOVI2   r7, 3
        CALL    p_tmpl
        LDA     r6, w_drop
        MOVI2   r7, 1
        B       A, @copy
@two:   LDA     r6, t_cmp2
        LDA     r7, t_cmp2_end - t_cmp2
@copy:  CALL    c_copy
        LDR3    r8, r12, P_CMPCC
        MOVI2   r2, 1
        XOR2    r8, r2                  ; the opposite (EQ NE, CC CS, HI LS, LT GE, GT LE)
        RET
@flag:  LDA     r6, t_if
        LDA     r7, t_if_end - t_if
        CALL    c_copy
        MOVI2   r8, 0                   ; EQ: the flag was 0
        RET

; c_leaves: the LEAVEs of the loop (back to its 0 on the LEAVE stack) go to HERE.
; Uses r0 .. r4, r6, r9, r10, r12.
c_leaves:
        LDR3    r12, r30, G_LSP
@l:     DECWR   r12
        LDR     r10, r12
        CMPI2   r10, 0
        B       EQ, @done
        LDR3    r6, r31, U_DP
        CALL    c_resolve
        B       A, @l
@done:  STR3    r12, r30, G_LSP
        B       A, c_label

; what is open in the definition (UNCL_FWD, UNCL_BACK): c_fopen an IF more, c_fclose one
; less, c_fhas there is one (ELSE); c_bopen, c_bclose the same for BEGIN DO FOR; c_dclose:
; a LOOP's, there must be a DO on the LEAVE stack too. None open: THROW -286, before
; anything is compiled or patched. They use r0, r1.
c_fopen:
        LDA     r1, UNCL_FWD
c_open: LDR     r0, r1
        INCR    r0
        STR     r0, r1
        RET
c_bopen:
        LDA     r1, UNCL_BACK
        B       A, c_open
c_dclose:
        LDA     r1, LEAVES
        LDR3    r0, r30, G_LSP
        CMP2    r0, r1
        B       EQ, c_none
c_bclose:
        LDA     r1, UNCL_BACK
        B       A, c_close
c_fclose:
        LDA     r1, UNCL_FWD
c_close:
        LDR     r0, r1
        CMPI2   r0, 0
        B       EQ, c_none
        DECR    r0
        STR     r0, r1
        RET
c_fhas: LDA     r1, UNCL_FWD
        LDR     r0, r1
        CMPI2   r0, 0
        B       EQ, c_none
        RET
c_none: MOVI2   r0, -128
        ADD2    r0, r0
        ADDI2   r0, -30                 ; -286
        B       A, throw_r0

; c_lpush: r10 onto the LEAVE stack. Uses r0.
c_lpush:
        LDR3    r0, r30, G_LSP
        STR     r10, r0
        INCWR   r0
        STR3    r0, r30, G_LSP
        RET

; templates: code that the control words copy (never run here)
t_if:   CMPI2   T, 0                    ; IF, UNTIL, WHILE: the flag, dropped
        DROP
t_if_end:
t_do:   SWAP                            ; DO ( limit start ): R = start, under it limit
        PUSH
        DROP
        PUSH
        DROP
t_do_end:
t_qdo:  CMP                             ; ?DO: EQ if limit = start
        SWAP
        PUSH
        DROP
        PUSH
        DROP
t_qdo_end:
t_loop: LDR3    r0, RSP, 4              ; LOOP: the limit first (2026-12-17: one
        INCR    R                       ; instruction before its use, no load-use
        CMP2    R, r0                   ; wait); the index + 1, = the limit?
t_loop_end:
t_ploop:                                ; +LOOP: did index - limit change its sign?
        LDR3    r1, RSP, 4              ; the limit first, as LOOP
        MOVR    r0, T
        DROP
        SUB3    r2, R, r1
        ADD2    R, r0
        SUB3    r3, R, r1
        XOR2    r2, r3
t_ploop_end:

; ================================================================ the dictionary
; The kernel's words, oldest first. A word's flags: F_IMMEDIATE (runs while
; compiling), F_COMPILE (only while compiling), F_IC both; inl > 0: its first inl
; bytes are copied into a definition instead of a call.

; ---------------------------------------------------------------- the stacks
        HEAD    w_dup, 0, "DUP", 3, 0, 1
        DUP
        RET
        HEAD    w_drop, 0, "DROP", 4, 0, 1
        DROP
        RET
        HEAD    w_swap, 0, "SWAP", 4, 0, 1
        SWAP
        RET
        HEAD    w_over, 0, "OVER", 4, 0, 1
        OVER
        RET
        HEAD    w_nip, 0, "NIP", 3, 0, 1
        NIP
        RET
        HEAD    w_tuck, 0, "TUCK", 4, 0, 1
        TUCK
        RET
        HEAD    w_rot, 0, "ROT", 3, 0, 1
        ROT
        RET
        HEAD    w_mrot, w_over, "-ROT", 4, 0, 1
        DROT
        RET
        HEAD    w_2dup, 0, "2DUP", 4, 0, 2
        OVER
        OVER
        RET
        HEAD    w_2drop, w_swap, "2DROP", 5, 0, 2
        DROP
        DROP
        RET
        HEAD    w_2swap, w_2drop, "2SWAP", 5, 0, 6
        ROT
        PUSH
        DROP
        ROT
        DUP
        POP
        RET
        HEAD    w_2over, w_rot, "2OVER", 5, 0, 10
        DUP
        LDR3    T, PSP, 12
        DUP
        LDR3    T, PSP, 12
        RET
        HEAD    w_qdup, 0, "?DUP", 4, 0, 0
        CMPI2   T, 0
        B       EQ, @r
        DUP
@r:     RET
        HEAD    w_pick, 0, "PICK", 4, 0, 0
        CMPI2   T, 0
        B       EQ, @s
        LSLI    2
        LDR3    T, PSP, T
        RET
@s:     MOV2    T, S
        RET
        HEAD    w_depth, 0, "DEPTH", 5, 0, 15
        MOV2    r0, PSP
        LDR3    r1, r31, U_S0
        SUB2    r1, r0
        DUP
        MOVR    T, r1
        ASRI    2
        RET
        HEAD    w_tor, 0, ">R", 2, F_COMPILE, 2
        PUSH
        DROP
        RET
        HEAD    w_rfrom, w_tor, "R>", 2, F_COMPILE, 2
        DUP
        POP
        RET
        HEAD    w_rfetch, 0, "R@", 2, F_COMPILE, 3
        DUP
        MOVR    T, R
        RET
        HEAD    w_2tor, w_2swap, "2>R", 3, F_COMPILE, 5
        SWAP
        PUSH
        DROP
        PUSH
        DROP
        RET
        HEAD    w_2rfrom, w_qdup, "2R>", 3, F_COMPILE, 5
        DUP
        POP
        DUP
        POP
        SWAP
        RET
        HEAD    w_rdup, w_2dup, "RDUP", 4, F_COMPILE, 1
        RDUP                            ; ( R: x -- x x ): DUP of the return stack
        RET
        HEAD    w_rdrop, w_2tor, "RDROP", 5, F_COMPILE, 1
        RDROP                           ; ( R: x -- ): DROP of the return stack
        RET

; ---------------------------------------------------------------- arithmetic, logic
        HEAD    w_plus, w_dup, "+", 1, 0, 1
        ADD
        RET
        HEAD    w_minus, 0, "-", 1, 0, 1
        SUB
        RET
        HEAD    w_and, 0, "AND", 3, 0, 1
        AND
        RET
        HEAD    w_or, w_tuck, "OR", 2, 0, 1
        OR
        RET
        HEAD    w_xor, 0, "XOR", 3, 0, 1
        XOR
        RET
        HEAD    w_invert, w_or, "INVERT", 6, 0, 1
        INV
        RET
        HEAD    w_negate, 0, "NEGATE", 6, 0, 1
        NEG
        RET
        HEAD    w_1plus, 0, "1+", 2, 0, 1
        INC
        RET
        HEAD    w_1minus, 0, "1-", 2, 0, 1
        DEC
        RET
        HEAD    w_2star, w_1plus, "2*", 2, 0, 1
        LSL
        RET
        HEAD    w_2slash, w_invert, "2/", 2, 0, 1
        ASR
        RET
        HEAD    w_cellplus, w_2rfrom, "CELL+", 5, 0, 1
        INCW
        RET
        HEAD    w_cells, w_minus, "CELLS", 5, 0, 2
        LSLI    2
        RET
        HEAD    w_charplus, w_cellplus, "CHAR+", 5, 0, 1
        INC
        RET
        HEAD    w_chars, w_cells, "CHARS", 5, 0, 1
        NOP
        RET
        HEAD    w_abs, w_plus, "ABS", 3, 0, 3
        ABS
        RET
        HEAD    w_min, w_2star, "MIN", 3, 0, 5
        MIN3    T, S, T
        NIP
        RET
        HEAD    w_max, w_and, "MAX", 3, 0, 5
        MAX3    T, S, T
        NIP
        RET
        HEAD    w_lshift, w_rdup, "LSHIFT", 6, 0, 5
        LSL3    T, S, T
        NIP
        RET
        HEAD    w_rshift, 0, "RSHIFT", 6, 0, 5
        LSR3    T, S, T
        NIP
        RET
        HEAD    w_arshift, 0, "ARSHIFT", 7, 0, 5
        ASR3    T, S, T                 ; ( x u -- x' ): the sign shifted in
        NIP
        RET
        HEAD    w_lrotate, w_drop, "LROTATE", 7, 0, 5
        ROL3    T, S, T                 ; ( x u -- x' ): rotated left by u (mod 32)
        NIP
        RET
        HEAD    w_rrotate, w_min, "RROTATE", 7, 0, 5
        ROR3    T, S, T                 ; ( x u -- x' ): rotated right by u (mod 32)
        NIP
        RET
        HEAD    w_umin, w_rdrop, "UMIN", 4, 0, 5
        MINU3   T, S, T
        NIP
        RET
        HEAD    w_umax, w_depth, "UMAX", 4, 0, 5
        MAXU3   T, S, T
        NIP
        RET
        HEAD    w_pcnt, w_max, "PCNT", 4, 0, 3
        PCNT                            ; ( x -- n ): the 1 bits of x, 0 .. 32
        RET
        HEAD    w_clz, w_1minus, "CLZ", 3, 0, 3
        CLZ                             ; ( x -- n ): the 0 bits above the highest 1, 0 .. 32
        RET
        HEAD    w_rbit, 0, "RBIT", 4, 0, 3
        RBIT                            ; ( x -- x' ): the bits reversed, bit 0 <-> bit 31
        RET
        HEAD    w_log2, 0, "LOG2", 4, 0, 7
        CLZ                             ; ( u -- n ): the highest 1 bit, 31 - CLZ (-1 for 0)
        INV                             ; ~n + 32 = 31 - n
        ADDI2   T, 32
        RET
        HEAD    w_star, 0, "*", 1, 0, 2
        MUL
        NIP
        RET
        HEAD    w_umstar, w_log2, "UM*", 3, 0, 2
        MUL
        SWAP
        RET
        HEAD    w_mstar, w_negate, "M*", 2, 0, 2
        SMUL
        SWAP
        RET
        HEAD    w_stod, 0, "S>D", 3, 0, 3
        DUP
        ASRI    31
        RET

; ---------------------------------------------------------------- double cells
; d is ( lo hi ): the high cell on top. r0, r1 the second double's cells.
        HEAD    w_umplus, w_2slash, "UM+", 3, 0, 4
        ADD                             ; ( u1 u2 -- u carry ): carry 0 / 1
        DUP
        SETB    CS
        RET
        HEAD    w_dplus, w_umax, "D+", 2, 0, 12
        MOVR    r1, T                   ; ( d1 d2 -- d )
        DROP
        MOVR    r0, T
        DROP
        ADD2    S, r0
        ADC2    T, r1
        RET
        HEAD    w_dminus, w_charplus, "D-", 2, 0, 12
        MOVR    r1, T                   ; ( d1 d2 -- d ): d1 - d2
        DROP
        MOVR    r0, T
        DROP
        SUB2    S, r0
        SBC2    T, r1
        RET
        HEAD    w_mplus, w_stod, "M+", 2, 0, 15
        DUP                             ; ( d n -- d' ): n sign-extended, then D+
        ASRI    31
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        ADD2    S, r0
        ADC2    T, r1
        RET
        HEAD    w_dnegate, 0, "DNEGATE", 7, 0, 11
        MOVI2   r0, 0                   ; ( d -- -d )
        SUB3    S, r0, S
        SBC3    T, r0, T
        RET
        HEAD    w_dabs, w_chars, "DABS", 4, 0, 0
        CMPI2   T, 0                    ; ( d -- ud )
        B       GE, @r
        MOVI2   r0, 0
        SUB3    S, r0, S
        SBC3    T, r0, T
@r:     RET
        HEAD    w_d2star, w_dplus, "D2*", 3, 0, 4
        SWAP                            ; ( d -- d*2 )
        LSL                             ; C = the low cell's bit 31
        SWAP
        ROLC
        RET
        HEAD    w_d2slash, 0, "D2/", 3, 0, 4
        ASR                             ; ( d -- d/2 ): C = the high cell's bit 0
        SWAP
        RORC
        SWAP
        RET
        HEAD    w_dzequal, 0, "D0=", 3, 0, 3
        OR                              ; ( d -- f )
        SET     TZ
        RET
        HEAD    w_dequal, w_umplus, "D=", 2, 0, 15
        MOVR    r1, T                   ; ( d1 d2 -- f )
        DROP
        MOVR    r0, T
        DROP
        XOR2    S, r0
        XOR2    T, r1
        OR
        SET     TZ
        RET
        HEAD    w_dless, w_umstar, "D<", 2, 0, 15
        MOVR    r1, T                   ; ( d1 d2 -- f ): signed
        DROP
        MOVR    r0, T
        DROP
        SUB2    S, r0
        SBC2    T, r1                   ; the flags of d1 - d2 (64 bits)
        NIP
        SET     LT
        RET
        HEAD    w_duless, w_dequal, "DU<", 3, 0, 15
        MOVR    r1, T                   ; ( ud1 ud2 -- f ): unsigned
        DROP
        MOVR    r0, T
        DROP
        SUB2    S, r0
        SBC2    T, r1
        NIP
        SET     LO
        RET

        HEAD    w_ummod, w_pick, "UM/MOD", 6, 0, 0
        MOVR    r2, T                   ; ( ud u -- urem uquot )
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        CMPI2   r2, 0
        B       EQ, divzero
        CALL    udiv
        MOVR    T, r3
        DUP
        MOVR    T, r0
        RET
        HEAD    w_smrem, w_lshift, "SM/REM", 6, 0, 0
        MOVR    r2, T                   ; ( d n -- rem quot ), symmetric
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        CMPI2   r2, 0
        B       EQ, divzero
        MOV2    r5, r1                  ; the remainder's sign
        XOR3    r6, r1, r2              ; the quotient's
        CMPI2   r1, 0
        B       GE, @p1
        MOVI2   r7, 0                   ; |d|
        SUB3    r0, r7, r0
        SBC3    r1, r7, r1
@p1:    ABS     r2, r2
        CALL    udiv
        CMPI2   r6, 0
        B       GE, @p2
        MOVI2   r7, 0
        SUB3    r0, r7, r0
@p2:    CMPI2   r5, 0
        B       GE, @p3
        MOVI2   r7, 0
        SUB3    r3, r7, r3
@p3:    MOVR    T, r3
        DUP
        MOVR    T, r0
        RET
        HEAD    w_fmmod, w_dnegate, "FM/MOD", 6, 0, 0
        MOV2    r12, T                  ; ( d n -- rem quot ), floored
        CALL    w_smrem
        CMPI2   S, 0
        B       EQ, @r
        XOR3    r0, S, r12
        B       PL, @r
        DEC
        ADD2    S, r12
@r:     RET
; /MOD, / and MOD divide a single number themselves (2026-12-20; before, they made a
; double of it and went through SM/REM and udiv): |n1| / |n2| with 33 DIVS, then the
; signs: the remainder's is n1's, the quotient's n1's xor n2's. The common case, nothing
; negative, runs straight through, with no jump. Use r0, r2, r5, r6, TMPL, the flags.
        HEAD    w_slashmod, w_abs, "/MOD", 4, 0, 0
        CMPI2   T, 0                    ; ( n1 n2 -- rem quot )
        B       EQ, divzero
        MOV2    r5, S                   ; the remainder's sign
        XOR3    r6, S, T                ; the quotient's
        ABS     r0, S
        ABS     r2, T
        DIV33
        MOV2    S, T
        MOV2    T, TMPL
        CMPI2   r6, 0
        B       LT, @nq
@q:     CMPI2   r5, 0
        B       LT, @nr
        RET
@nq:    NEG
        B       A, @q
@nr:    MOVI2   r0, 0
        SUB3    S, r0, S
        RET
        HEAD    w_slash, w_ummod, "/", 1, 0, 0
        CMPI2   T, 0                    ; ( n1 n2 -- quot )
        B       EQ, divzero
        XOR3    r6, S, T
        ABS     r0, S
        ABS     r2, T
        DIV33
        MOV2    T, TMPL
        NIP
        CMPI2   r6, 0
        B       LT, @nq
        RET
@nq:    NEG
        RET
        HEAD    w_mod, w_rfetch, "MOD", 3, 0, 0
        CMPI2   T, 0                    ; ( n1 n2 -- rem )
        B       EQ, divzero
        MOV2    r5, S
        ABS     r0, S
        ABS     r2, T
        DIV33
        NIP
        CMPI2   r5, 0
        B       LT, @nr
        RET
@nr:    NEG
        RET
        HEAD    w_ssmod, w_dminus, "*/MOD", 5, 0, 0
        PUSH                            ; ( n1 n2 n3 -- rem quot ), n1 * n2 in 64 bits
        DROP
        SMUL
        SWAP
        DUP
        POP
        B       A, w_smrem
        HEAD    w_starslash, w_dabs, "*/", 2, 0, 0
        CALL    w_ssmod
        NIP
        RET

; ---------------------------------------------------------------- comparisons
        HEAD    w_equal, w_starslash, "=", 1, 0, 4
        CMP
        NIP
        SET     EQ
        RET
        HEAD    w_nequal, w_arshift, "<>", 2, 0, 4
        CMP
        NIP
        SET     NE
        RET
        HEAD    w_less, w_mstar, "<", 1, 0, 4
        CMP
        NIP
        SET     LT
        RET
        HEAD    w_greater, 0, ">", 1, 0, 4
        CMP
        NIP
        SET     GT
        RET
        HEAD    w_uless, w_ssmod, "U<", 2, 0, 4
        CMP
        NIP
        SET     LO
        RET
        HEAD    w_ugreater, w_star, "U>", 2, 0, 4
        CMP
        NIP
        SET     HI
        RET
        HEAD    w_zequal, 0, "0=", 2, 0, 2
        SET     TZ
        RET
        HEAD    w_znequal, w_d2star, "0<>", 3, 0, 3
        SET     TZ
        INV
        RET
        HEAD    w_zless, 0, "0<", 2, 0, 2
        ASRI    31
        RET
        HEAD    w_zgreater, w_fmmod, "0>", 2, 0, 5
        CMPI2   T, 0
        SET     GT
        RET
        HEAD    w_lesseq, w_equal, "<=", 2, 0, 4
        CMP
        NIP
        SET     LE
        RET
        HEAD    w_greatereq, w_greater, ">=", 2, 0, 4
        CMP
        NIP
        SET     GE
        RET
        HEAD    w_ulesseq, w_ugreater, "U<=", 3, 0, 4
        CMP
        NIP
        SET     LS
        RET
        HEAD    w_ugreatereq, w_ulesseq, "U>=", 3, 0, 4
        CMP
        NIP
        SET     HS
        RET
        HEAD    w_zlesseq, w_zgreater, "0<=", 3, 0, 5
        CMPI2   T, 0
        SET     LE
        RET
        HEAD    w_zgreatereq, w_zlesseq, "0>=", 3, 0, 3
        ASRI    31                      ; -1 if negative, then the other way
        INV
        RET
        HEAD    w_within, 0, "WITHIN", 6, 0, 11
        OVER                            ; ( x lo hi -- f ): x - lo U< hi - lo
        SUB
        PUSH
        DROP
        SUB
        DUP
        POP
        CMP
        NIP
        SET     LO
        RET
        HEAD    w_true, w_greatereq, "TRUE", 4, 0, 3
        DUP
        LIT8    -1
        RET
        HEAD    w_false, w_zgreatereq, "FALSE", 5, 0, 3
        DUP
        LIT8    0
        RET
        HEAD    w_bl, w_false, "BL", 2, 0, 3
        DUP
        LIT8    ' '
        RET

; ---------------------------------------------------------------- memory
        HEAD    w_fetch, w_nip, "@", 1, 0, 3
        LDR     T, T
        RET
        HEAD    w_store, w_duless, "!", 1, 0, 5
        STR     S, T
        DROP
        DROP
        RET
        HEAD    w_cfetch, w_mrot, "C@", 2, 0, 3
        LDRB    T, T
        RET
        HEAD    w_cstore, w_smrem, "C!", 2, 0, 5
        STRB    S, T
        DROP
        DROP
        RET
        HEAD    w_plusstore, w_zless, "+!", 2, 0, 11
        LDR     r0, T
        ADD2    r0, S
        STR     r0, T
        DROP
        DROP
        RET
        HEAD    w_2fetch, w_mod, "2@", 2, 0, 9
        DUP
        LDR3    T, T, 4
        SWAP
        LDR     T, T
        RET
        HEAD    w_2store, w_ugreatereq, "2!", 2, 0, 14
        STR     S, T
        LDR3    r0, PSP, 4
        STR3    r0, T, 4
        DROP
        DROP
        DROP
        RET
        HEAD    w_count, w_nequal, "COUNT", 5, 0, 7
        LDRB    r0, T
        INC
        DUP
        MOVR    T, r0
        RET
        HEAD    w_sstring, w_true, "/STRING", 7, 0, 8
        MOVR    r0, T
        DROP
        SUBR    T, r0
        ADD2    S, r0
        RET
        HEAD    w_cmove, w_xor, "CMOVE", 5, 0, 0
        MOVR    r2, T                   ; ( from to n -- ), upwards
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
; Upwards, as byte by byte from the lowest address, but by whole 16-byte lines or
; words when from and to are at the same offset in one (then they are at least 16
; or 4 apart, so a line or word is read only after all of its bytes are written:
; the result is that of the bytes, even for to = from + 1 .. which goes by bytes).
move_up:
        CMPI2   r2, 16
        B       LT, cmove_up            ; under 16 bytes (or n <= 0): byte by byte
        XOR3    r4, r0, r1              ; the bits where from and to differ
        MOVI2   r6, 15
        AND3    r5, r4, r6
        B       EQ, @fast               ; same place in a 16-byte line: whole lines
        MOVI2   r6, 3
        AND3    r5, r4, r6
        B       NE, @u                  ; not in the same place in a word
; r6 = the chunk's mask: 15 (lines of 16 bytes) or 3 (words); n >= 16
@fast:  CMP2    r1, r0
        B       EQ, @ret                ; to = from: nothing to do
        MOVI2   r5, 0
        SUB2    r5, r0
        AND2    r5, r6                  ; r5 = the bytes up to a chunk's boundary
        B       EQ, @a
        SUB2    r2, r5
@h:     LDRB    r3, r0
        STRB    r3, r1
        INCR    r0
        INCR    r1
        DECR    r5
        B       NE, @h
@a:     CMPI2   r6, 15
        B       NE, @w
        MOVI2   r7, 4
        LSR3    r5, r2, r7              ; the whole lines
        B       EQ, @t
        DECR    r5                      ; NEXT runs the body r5 + 1 times
@l:     LDR     r8, r0
        LDR3    r9, r0, 4
        LDR3    r10, r0, 8
        LDR3    r11, r0, 12
        STR     r8, r1
        STR3    r9, r1, 4
        STR3    r10, r1, 8
        STR3    r11, r1, 12
        ADDI2   r0, 16
        ADDI2   r1, 16
        NEXT    r5, @l
        B       A, @t
@ret:   RET                             ; (to = from)
; from and to at different places in a word: each word written is made of two that are
; read. Not for to = from + 1 .. from + n - 1, where the bytes written are read again
@u:     SUB3    r4, r1, r0
        CMP2    r4, r2
        B       LO, cmove_up
        MOVI2   r5, 0
        SUB2    r5, r1
        AND2    r5, r6                  ; r5 = the bytes up to a word of to (r6 = 3)
        B       EQ, @ua
        SUB2    r2, r5
@uh:    LDRB    r3, r0
        STRB    r3, r1
        INCR    r0
        INCR    r1
        DECR    r5
        B       NE, @uh
@ua:    AND3    r7, r0, r6              ; r7 = from's place in its word, 1 .. 3
        SUB2    r0, r7
        MOVI2   r9, 3
        LSL2    r7, r9                  ; in bits
        MOVI2   r8, 32
        SUB2    r8, r7
        MOVI2   r9, 2
        LSR3    r5, r2, r9              ; the whole words (at least 3)
        DECR    r5
        LDR     r3, r0
@ul:    LDR3    r10, r0, 4
        LSR2    r3, r7
        LSL3    r11, r10, r8
        OR2     r3, r11
        STR     r3, r1
        MOV2    r3, r10
        INCWR   r0
        INCWR   r1
        NEXT    r5, @ul
        MOVI2   r9, 3
        LSR2    r7, r9
        ADD2    r0, r7                  ; from's next byte
        B       A, @t
@w:     MOVI2   r7, 2
        LSR3    r5, r2, r7              ; the whole words (at least 3)
        DECR    r5
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r5
        .align  16
@wl:    LDR     r3, r0
        STR     r3, r1
        INCWR   r0
        INCWR   r1
        UNEXT   @wl
@t:     AND2    r2, r6                  ; the bytes left over
cmove_up:
        CMPI2   r2, 0
        B       LE, @r
        LDRB    r3, r0
        STRB    r3, r1
        INCR    r0
        INCR    r1
        DECR    r2
        B       A, cmove_up
@r:     RET
        HEAD    w_cmoveup, w_umin, "CMOVE>", 6, 0, 0
        MOVR    r2, T                   ; ( from to n -- ), downwards
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
; Downwards, as byte by byte from the highest address, by lines or words as
; move_up does.
move_down:
        CMPI2   r2, 16
        B       LT, cmove_down
        XOR3    r4, r0, r1
        MOVI2   r6, 15
        AND3    r5, r4, r6
        B       EQ, @fast
        MOVI2   r6, 3
        AND3    r5, r4, r6
        B       NE, cmove_down
@fast:  CMP2    r1, r0
        B       EQ, @ret
        ADD2    r0, r2                  ; from the ends
        ADD2    r1, r2
        AND3    r5, r0, r6              ; r5 = the bytes above a chunk's boundary
        B       EQ, @a
        SUB2    r2, r5
@h:     DECR    r0
        DECR    r1
        LDRB    r3, r0
        STRB    r3, r1
        DECR    r5
        B       NE, @h
@a:     CMPI2   r6, 15
        B       NE, @w
        MOVI2   r7, 4
        LSR3    r5, r2, r7              ; the whole lines
        B       EQ, @t
        DECR    r5
@l:     LDR3    r8, r0, -16
        LDR3    r9, r0, -12
        LDR3    r10, r0, -8
        LDR3    r11, r0, -4
        STR3    r8, r1, -16
        STR3    r9, r1, -12
        STR3    r10, r1, -8
        STR3    r11, r1, -4
        ADDI2   r0, -16
        ADDI2   r1, -16
        NEXT    r5, @l
        B       A, @t
@ret:   RET                             ; (to = from)
@w:     MOVI2   r7, 2
        LSR3    r5, r2, r7              ; the whole words (at least 3)
        DECR    r5
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r5
        .align  16
@wl:    DECWR   r0
        DECWR   r1
        LDR     r3, r0
        STR     r3, r1
        UNEXT   @wl
@t:     AND2    r2, r6                  ; the bytes left over, below r0 / r1:
        SUB2    r0, r2                  ; cmove_down starts at from + n, to + n
        SUB2    r1, r2
cmove_down:
        ADD2    r0, r2
        ADD2    r1, r2
@l:     CMPI2   r2, 0
        B       LE, @r
        DECR    r0
        DECR    r1
        LDRB    r3, r0
        STRB    r3, r1
        DECR    r2
        B       A, @l
@r:     RET
        HEAD    w_move, w_d2slash, "MOVE", 4, 0, 0
        MOVR    r2, T                   ; ( from to n -- ), either way
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        SUB3    r3, r1, r0
        CMP2    r3, r2
        B       LO, move_down           ; to in from .. from + n - 1: highest address first
        B       A, move_up
        HEAD    w_fill, w_move, "FILL", 4, 0, 0
        MOVR    r2, T                   ; ( a n c -- )
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        CMPI2   r1, 16
        B       LT, @l                  ; few: byte by byte
        MOVI2   r6, 3
@h:     AND3    r5, r0, r6              ; bytes up to a word
        B       EQ, @w
        STRB    r2, r0
        INCR    r0
        DECR    r1
        B       A, @h
@w:     MOVI2   r7, 24                  ; the byte four times (its low 8 bits)
        LSL2    r2, r7
        MOVI2   r7, 8
        LSR3    r3, r2, r7
        OR2     r2, r3
        MOVI2   r7, 16
        LSR3    r3, r2, r7
        OR2     r2, r3
        MOVI2   r7, 4
        LSR3    r5, r1, r7              ; 16 bytes at a time
        B       EQ, @t
        DECR    r5
@f:     STR     r2, r0
        STR3    r2, r0, 4
        STR3    r2, r0, 8
        STR3    r2, r0, 12
        ADDI2   r0, 16
        NEXT    r5, @f
@t:     MOVI2   r6, 15
        AND2    r1, r6                  ; the bytes left over
@l:     CMPI2   r1, 0
        B       LE, @r
        STRB    r2, r0
        INCR    r0
        DECR    r1
        B       A, @l
@r:     RET

; ---------------------------------------------------------------- variables
        USERV   w_base, w_within, "BASE", 4, U_BASE
        USERV   w_state, w_sstring, "STATE", 5, U_STATE
        USERV   w_toin, w_zequal, ">IN", 3, U_IN
; @chain COMPUTER
; the hardware's words: in the word list COMPUTER (searched after FORTH), a chain of
; their own: the frame counter and the clock here, the screen, the SD
; card and the fonts below
        GLOBV   w_frames, 0, "FRAMES", 6, G_FRAMES
        GLOBV   w_jiffies, 0, "JIFFIES", 7, G_FRAMES
        GLOBV   w_clockj, 0, "CLOCK-JIFFY", 11, G_JIFFY
        GLOBV   w_clock, 0, "CLOCK", 5, G_CLOCK
        GLOBV   w_vrate, 0, "VSYNC-RATE", 10, G_VRATE
        GLOBV   w_days, 0, "DAYS", 4, G_DAYS
        GLOBV   w_breakms, 0, "BREAK-MS", 8, G_BRKMS
        GLOBV   w_millis, 0, "MILLIS", 6, G_TICKS
        GLOBV   w_clockrtc, 0, "CLOCK-RTC", 9, G_RTC
; GUI-CODE ( -- a ): the GUI running now, by its code (0: none; LCARS 1). A GUI sets
; it when it starts and clears it when it ends, so it does not start twice and a
; program knows the screen is the GUI's. GUI-XT ( -- a ): the xt that starts the GUI
; loaded last (0: none yet), set by the GUI when it is loaded: GUI-XT @ EXECUTE
        HEAD    w_guicode, 0, "GUI-CODE", 8, 0, 0
        PUSHL   GUI_CODE
        RET
        HEAD    w_guixt, 0, "GUI-XT", 6, 0, 0
        PUSHL   GUI_XT
        RET
; @chain SYSTEM
; the system's variables: in the word list SYSTEM (ALSO SYSTEM finds them), a chain of
; their own
        USERV   w_context, 0, "CONTEXT", 7, U_CONTEXT
        USERV   w_norder, 0, "#ORDER", 6, U_NORDER
        USERV   w_current, w_context, "CURRENT", 7, U_CURRENT
; UNCLOSED ( -- a ): two cells, how many IF WHILE, and how many BEGIN DO FOR, of the
; definition are open. A word that compiles more (or fewer) of their ends corrects them
        HEAD    w_unclosed, 0, "UNCLOSED", 8, 0, 0
        PUSHL   UNCL_FWD
        RET
; INLINE-MAX ( -- a ): ; marks a colon word of at most so many bytes of code to be inlined
        HEAD    w_inlmax, 0, "INLINE-MAX", 10, 0, 0
        PUSHL   INLINE_MAX
        RET
; DICT-LIMIT! ( a -- ): the dictionary ends at a, the FORTH heap (ALLOCATE: G_HEAP)
; begins there and goes up to LISP-HEAP; COLD sets it back to DICT_END / HEAP0. a must be
; on a 16-byte line, not below HERE and not above LISP-HEAP (else THROW -24); the FORTH
; heap must be empty (else THROW -279: its blocks would be lost). The Lisp heap stays
        HEAD    w_dictlim, 0, "DICT-LIMIT!", 11, 0, 0
        CALL    fheap_check             ; THROW -279 when in use
        MOV2    r0, T                   ; r0 = a
        MOVI2   r1, 15
        AND2    r1, r0
        B       NE, @bad                ; not on a 16-byte line
        LDR3    r1, r31, U_DP
        CMP2    r0, r1
        B       LO, @bad                ; below HERE
        LDA     r1, LISP_HEAP
        LDR3    r1, r1, 0
        CMP2    r0, r1
        B       HI, @bad                ; above the FORTH heap's end
        STR3    T, r30, G_DICTEND       ; the dictionary's end (UNUSED)
        STR3    T, r30, G_HEAP          ; the FORTH heap's start
        DROP
        CALL    heap_init               ; the FORTH heap: one free block again
        RET
@bad:   MOVI2   r0, -24
        B       A, throw_r0
; LISP-LIMIT! ( a -- ): the FORTH heap ends at a, the Lisp heap (CONS: L, HLIM; Scheme's
; two spaces) begins there and goes up to HEAP_END; COLD sets it back to LHEAP0. For the
; startup block, before anything is ALLOCATEd or CONSed: a must be on a 16-byte line,
; not below the FORTH heap's start (G_HEAP) and not above HEAP_END (else THROW -24), and
; both heaps must be empty (else THROW -279, -274)
        HEAD    w_lisplim, 0, "LISP-LIMIT!", 11, 0, 0
        CALL    fheap_check             ; THROW -279 when in use
        CALL    lheap_check             ; THROW -274 when in use
        MOV2    r0, T                   ; r0 = a
        MOVI2   r1, 15
        AND2    r1, r0
        B       NE, @bad                ; not on a 16-byte line
        LDR3    r1, r30, G_HEAP
        CMP2    r0, r1
        B       LO, @bad                ; below the FORTH heap's start
        LDA     r1, HEAP_END
        CMP2    r0, r1
        B       HI, @bad                ; above the Lisp heap's end
        LDA     r1, LISP_HEAP
        STR3    T, r1, 0                ; the split
        ADDI2   T, 1
        MOVR    L, T                    ; the CONS heap's first cell (tagged: + 1)
        DROP
        CALL    heap_init               ; the FORTH heap: one free block over its new size
        RET
@bad:   MOVI2   r0, -24
        B       A, throw_r0
; FORTH-HEAP ( -- a ): the FORTH heap's start (DICT-LIMIT! sets it). LISP-HEAP ( -- a ):
; the Lisp heap's start, the FORTH heap's end (LISP-LIMIT! sets it); it ends at HEAP_END
        GLOBV   w_fheap, 0, "FORTH-HEAP", 10, G_HEAP
        HEAD    w_lheap, 0, "LISP-HEAP", 9, 0, 0
        PUSHL   LISP_HEAP
        RET
; @chain ROOT
; the words found whatever the search order is: (FIND) searches ROOT after it, a
; chain of its own; wordlists.fs adds FORTH ONLY ALSO PREVIOUS ORDER ...
        HEAD    w_forthwl, 0, "FORTH-WORDLIST", 14, 0, 0
        PUSHL   WL_FORTH
        RET
        HEAD    w_rootwl, 0, "ROOT-WORDLIST", 13, 0, 0
        PUSHL   WL_ROOT
        RET
; @chain FORTH
        HEAD    w_syswl, w_fill, "SYSTEM-WORDLIST", 15, 0, 0
        PUSHL   WL_SYSTEM
        RET
        HEAD    w_compwl, w_pcnt, "COMPUTER-WORDLIST", 17, 0, 0
        PUSHL   WL_COMPUTER
        RET
        HEAD    w_hex, w_store, "HEX", 3, 0, 0
        MOVI2   r0, 16
        STR3    r0, r31, U_BASE
        RET
        HEAD    w_decimal, w_slashmod, "DECIMAL", 7, 0, 0
        MOVI2   r0, 10
        STR3    r0, r31, U_BASE
        RET
        HEAD    w_pad, w_decimal, "PAD", 3, 0, 5
        DUP
        LDR3    T, r31, U_PAD
        RET
        HEAD    w_source, w_rrotate, "SOURCE", 6, 0, 10
        DUP
        LDR3    T, r31, U_SOURCE
        DUP
        LDR3    T, r31, U_NSOURCE
        RET

; ---------------------------------------------------------------- the dictionary
        HEAD    w_here, w_znequal, "HERE", 4, 0, 5
        DUP
        LDR3    T, r31, U_DP
        RET
        HEAD    w_allot, w_mplus, "ALLOT", 5, 0, 0
        LDR3    r0, r31, U_DP
        ADD2    r0, T
        STR3    r0, r31, U_DP
        DROP
        RET
        HEAD    w_align, w_2fetch, "ALIGN", 5, 0, 0
        LDR3    r0, r31, U_DP
        ADDI2   r0, 3
        MOVI2   r1, -4
        AND2    r0, r1
        STR3    r0, r31, U_DP
        RET
        HEAD    w_aligned, w_rshift, "ALIGNED", 7, 0, 8
        ADDI2   T, 3
        MOVI2   r0, -4
        ANDR    T, r0
        RET
        HEAD    w_comma, w_less, ",", 1, 0, 0
        LDR3    r0, r31, U_DP           ; ( x -- ), at HERE aligned
        ADDI2   r0, 3
        MOVI2   r1, -4
        AND2    r0, r1
        STR     T, r0
        INCWR   r0
        STR3    r0, r31, U_DP
        DROP
        RET
        HEAD    w_ccomma, w_here, "C,", 2, 0, 0
        LDR3    r0, r31, U_DP
        STRB    T, r0
        INCR    r0
        STR3    r0, r31, U_DP
        DROP
        RET
        HEAD    w_unused, w_slash, "UNUSED", 6, 0, 0
        DUP
        LDR3    r0, r31, U_DP
        LDR3    T, r30, G_DICTEND
        SUBR    T, r0
        RET
        HEAD    w_tobody, w_count, ">BODY", 5, 0, 3
        ADDI2   T, BODY
        RET
        HEAD    w_execute, w_ccomma, "EXECUTE", 7, 0, 0
        PUSH                            ; R = xt: RET jumps there, it returns to our
        DROP                            ; caller
        RET

; ---------------------------------------------------------------- tasks
        HEAD    w_pause, w_allot, "PAUSE", 5, 0, 0
        DUP                             ; T and S into memory
        DUP
        PUSH                            ; R (where this task goes on) too
        MOV2    r0, PSP
        STR3    r0, r31, U_SPSAVE
        MOV2    r0, RSP
        STR3    r0, r31, U_RPSAVE
        MOV2    r0, FP
        STR3    r0, r31, U_FPSAVE
        MOV2    r0, LSP                 ; the Lisp stack (Scheme: a stack per task)
        STR3    r0, r31, U_LSP
        MOV2    r0, LSPL
        STR3    r0, r31, U_LSPL
        MOV2    r0, LSPH
        STR3    r0, r31, U_LSPH
        MOVI2   r0, 1                   ; in PAUSE (the break key: irq_timer0)
        STR3    r0, r30, G_PSTATE
        MOV2    r1, r31                 ; where the round starts
@again: CLRE
@scan:  LDR3    r31, r31, U_LINK        ; the next task ...
        LDR3    r0, r31, U_STATUS
        CMPI2   r0, 0
        B       NE, @run                ; ... that is awake
        CMP2    r31, r1
        B       NE, @scan
        WAIT                            ; none: wait for an interrupt (with E = 0:
        SETE                            ; no wake-up is lost), then let it in: fetch
        B       A, @again               ; injects it at the branch's target, before
                                        ; the CLRE (isa.md, WAIT)
@run:   LDR3    r0, r31, U_PSPL         ; its limits, then its stacks
        MOV2    PSPL, r0
        LDR3    r0, r31, U_PSPH
        MOV2    PSPH, r0
        LDR3    r0, r31, U_RSPL
        MOV2    RSPL, r0
        LDR3    r0, r31, U_RSPH
        MOV2    RSPH, r0
        LDR3    r0, r31, U_LSPL
        MOV2    LSPL, r0
        LDR3    r0, r31, U_LSPH
        MOV2    LSPH, r0
        LDR3    r0, r31, U_LSP
        MOV2    LSP, r0
        LDR3    r0, r31, U_FPSAVE
        MOV2    FP, r0
        LDR3    r0, r31, U_RPSAVE
        MOV2    RSP, r0
        LDR3    r0, r31, U_SPSAVE
        MOV2    PSP, r0
        SETE
        POP                             ; R: where it goes on
        DROP
        DROP                            ; T, S
        LDR3    r0, r30, G_BRKTO        ; a break waits for this task?
        CMP2    r0, r31
        B       EQ, @brk
@out:   MOVI2   r0, 2                   ; out of PAUSE
        STR3    r0, r30, G_PSTATE
        RET
@brk:   MOVI2   r0, 2
        STR3    r0, r30, G_PSTATE
        LDR3    r0, r31, U_NOBRK        ; BREAK-OFF: not yet
        CMPI2   r0, 0
        B       NE, @out
        B       A, brk_throw
        HEAD    w_breakoff, w_execute, "BREAK-OFF", 9, 0, 0
brk_off:                                ; ( -- ): the break key waits; uses r1
        LDR3    r1, r31, U_NOBRK
        INCR    r1
        STR3    r1, r31, U_NOBRK
        RET
        HEAD    w_breakon, w_lrotate, "BREAK-ON", 8, 0, 0
brk_on: LDR3    r1, r31, U_NOBRK        ; ( -- ): ends one BREAK-OFF; uses r1
        CMPI2   r1, 0
        B       EQ, @r
        ADDI2   r1, -1
        STR3    r1, r31, U_NOBRK        ; (no flags)
        B       NE, @r
        LDR3    r1, r30, G_BRKTO        ; the last one, and a break waited: now
        CMP2    r1, r31
        B       EQ, brk_throw
@r:     RET
        HEAD    w_stop, w_cmoveup, "STOP", 4, 0, 0
        MOVI2   r0, 0
        STR3    r0, r31, U_STATUS
        B       A, w_pause
        HEAD    w_wake, w_clz, "WAKE", 4, 0, 0
        MOVI2   r0, 1                   ; ( task -- )
        STR3    r0, T, U_STATUS
        DROP
        RET
        HEAD    w_sleep, w_compwl, "SLEEP", 5, 0, 0
        MOVI2   r0, 0                   ; ( task -- ), until WAKE: the timer must not
        STR3    r0, T, U_MS             ; wake it, so a wait in MS is over then
        STR3    r0, T, U_STATUS
        DROP
        RET
        HEAD    w_upfetch, w_breakon, "UP@", 3, 0, 4
        DUP                             ; ( -- task ): the running task's UP
        MOV2    T, r31
        RET

; ---------------------------------------------------------------- the terminal
        HEAD    w_emit, w_state, "EMIT", 4, 0, 0
        DUP                             ; the task's 'EMIT
        LDR3    T, r31, U_EMIT
        PUSH
        DROP
        RET
        HEAD    w_key, w_stop, "KEY", 3, 0, 0
        DUP                             ; the task's 'KEY
        LDR3    T, r31, U_KEY
        PUSH
        DROP
        RET
        HEAD    w_keyq, w_plusstore, "KEY?", 4, 0, 0
        DUP
        LDR3    r0, r30, G_INTAIL
        LDR3    r1, r30, G_INHEAD
        CMP2    r0, r1
        SET     NE
        RET
; (EMIT) ( c -- ): into the serial port's output queue (asleep while it is full),
; then onto the screen
        HEAD    w_pemit, w_pad, "(EMIT)", 6, 0, 0
@again: CLRE
        LDR3    r1, r30, G_OUTHEAD
        MOV2    r2, r1
        INCR    r2
        LDR3    r3, r30, G_QMASK
        AND2    r2, r3
        LDR3    r3, r30, G_OUTTAIL
        CMP2    r2, r3
        B       NE, @room
        MOVI2   r4, 0                   ; full: asleep until the TX interrupt
        STR3    r4, r31, U_STATUS
        STR3    r31, r30, G_OUTWAIT
        SETE
        CALL    w_pause
        B       A, @again
@room:  LDR3    r4, r30, G_OUTQB
        ADD2    r4, r1
        STRB    T, r4
        STR3    r2, r30, G_OUTHEAD
        LDR3    r4, r30, G_UART
        MOVI2   r5, 3
        STR3    r5, r4, 12              ; CTRL: RXIE, TXIE
        SETE
        MOVR    r0, T
        DROP
        B       A, scr_putc
; (KEY) ( -- c ): the next character of the input queue (asleep while it is empty)
        HEAD    w_pkey, w_syswl, "(KEY)", 5, 0, 0
@again: CLRE
        LDR3    r0, r30, G_INTAIL
        LDR3    r1, r30, G_INHEAD
        CMP2    r0, r1
        B       NE, @got
        MOVI2   r2, 0                   ; empty: asleep until a character comes
        STR3    r2, r31, U_STATUS
        STR3    r31, r30, G_INWAIT
        SETE
        CALL    cursor_on
        CALL    w_pause
        B       A, @again
@got:   LDR3    r1, r30, G_INQB
        ADD2    r1, r0
        INCR    r0
        LDR3    r2, r30, G_QMASK
        AND2    r0, r2
        STR3    r0, r30, G_INTAIL
        SETE
        DUP
        LDRB    T, r1
        CMPI2   T, 3                    ; Ctrl-C, read as a key: no break (irq_timer0)
        B       NE, cursor_off
        MOVI2   r0, 0
        STR3    r0, r30, G_BRKT
        STR3    r0, r30, G_BRKTO
        B       A, cursor_off
        HEAD    w_type, w_emit, "TYPE", 4, 0, 0
        CALL    need2
        CMPI2   T, 0                    ; ( a n -- )
        B       LE, @done
@l:     OVER
        LDRB    T, T
        CALL    w_emit
        INCR    S
        DEC
        B       NE, @l
@done:  DROP
        DROP
        RET
; need2 ( a n -- a n ): THROW -4 when they are not both there. Without it TYPE and DUMP on
; an empty stack took an n from below it and sent memory without end. Uses r0, r1
need2:  MOV2    r0, T
        MOV2    r1, S
        DROP                            ; the hardware's check: only a pop has it
        DROP
        DUP
        MOV2    T, r1
        DUP
        MOV2    T, r0
        RET
        HEAD    w_cr, w_pemit, "CR", 2, 0, 0
        PUSHL   13
        CALL    w_emit
        PUSHL   10
        B       A, w_emit
        HEAD    w_space, w_type, "SPACE", 5, 0, 0
        PUSHL   ' '
        B       A, w_emit
        HEAD    w_spaces, w_aligned, "SPACES", 6, 0, 0
@l:     CMPI2   T, 0                    ; ( n -- )
        B       LE, @done
        CALL    w_space
        DEC
        B       A, @l
@done:  DROP
        RET
        HEAD    w_page, w_comma, "PAGE", 4, 0, 0
        MOVI2   r0, 0                   ; the text window blank, not scrolled, the
        STR3    r0, r30, G_WOFF         ; cursor at its top (the rows outside it stay)
        CALL    set_scroll
        LDR3    r1, r30, G_WTOP
        CALL    row_addr
        MOV2    r4, r0
        LDR3    r1, r30, G_WROWS        ; rows * 80 - 1 words
        MOVI2   r2, 4
        LSL3    r3, r1, r2
        MOVI2   r2, 6
        LSL2    r1, r2
        ADD2    r1, r3
        DECR    r1
        MOV2    r7, r1
        CALL    blank_words
        MOVI2   r0, 0
        STR3    r0, r30, G_COL
        STR3    r0, r30, G_CURSOR
        LDR3    r0, r30, G_WTOP
        STR3    r0, r30, G_ROW
        RET
        HEAD    w_atxy, w_unused, "AT-XY", 5, 0, 0
        MOVR    r1, T                   ; ( col row -- ): the screen's cursor
        DROP
        MOVR    r0, T
        DROP
        MOVI2   r2, 79
        MINU2   r0, r2
        MOVI2   r2, 59
        MINU2   r1, r2
        STR3    r0, r30, G_COL
        STR3    r1, r30, G_ROW
        RET
; @chain COMPUTER
; TEXT-WINDOW ( top rows -- ): rows top .. top + rows - 1 are the text window, the
; rows that scroll; then PAGE (the window blank, the cursor at its top). top 0 .. 59,
; rows 1 .. 60 - top (clamped). The rows outside it keep their text and do not
; scroll: graphics, a status line, ...
        HEAD    w_twin, 0, "TEXT-WINDOW", 11, 0, 0
        MOVR    r1, T                   ; rows
        DROP
        MOVR    r0, T                   ; top
        DROP
        MOVI2   r2, 59
        MINU2   r0, r2
        MOVI2   r2, 60
        SUB2    r2, r0                  ; the rows from top down
        MINU2   r1, r2
        CMPI2   r1, 0
        B       NE, @ok
        MOVI2   r1, 1
@ok:    STR3    r0, r30, G_WTOP
        STR3    r1, r30, G_WROWS
        B       A, w_page
; TEXT-WINDOW@ ( -- top rows ): the text window
        HEAD    w_twinat, 0, "TEXT-WINDOW@", 12, 0, 0
        DUP
        LDR3    T, r30, G_WTOP
        DUP
        LDR3    T, r30, G_WROWS
        RET
; ---------------------------------------------------------------- text and graphics
; Each text cell says itself whether its 8 x 8 block shows text or pixels (its LAYER);
; the text and the pixels are both kept, whatever is shown. A character written anew
; brings its own LAYER (COLOURS': 0, text, unless LAYER! chose another): it shows, and
; CLS, PAGE and scrolling make their rows text; so CLS first, then GRAPHIC. Rows and columns are the screen's
; (0 .. 59, 0 .. 79), pixels x 0 .. 639, y 0 .. 479; what lies outside is left out.
; CLS ( -- ): all 60 rows of text blank (a space in the colours), the text window
; not scrolled, the cursor at its top
        HEAD    w_cls, 0, "CLS", 3, 0, 0
        MOVI2   r0, 0
        STR3    r0, r30, G_WOFF
        CALL    set_scroll
        MOVI2   r4, TEXT >> 16
        MOVI2   r2, 16
        LSL2    r4, r2
        LDA     r7, 60 * 80 - 1
        CALL    blank_words
        MOVI2   r0, 0
        STR3    r0, r30, G_COL
        STR3    r0, r30, G_CURSOR
        LDR3    r0, r30, G_WTOP
        STR3    r0, r30, G_ROW
        RET
; CLG ( -- ): all the pixels in the paper colour
        HEAD    w_clg, 0, "CLG", 3, 0, 0
        LDR3    r1, r30, G_COLOURS      ; the paper: byte 2
        MOVI2   r2, 8
        LSL2    r1, r2
        MOVI2   r2, 24
        LSR2    r1, r2
        MOVI2   r2, 8
        LSL3    r3, r1, r2
        OR2     r1, r3                  ; in bytes 0, 1
        MOVI2   r2, 16
        LSL3    r3, r1, r2
        OR2     r1, r3                  ; in all four
        MOVI2   r4, PIXELS >> 16
        LSL2    r4, r2
        LDA     r7, 480 * 640 / 4 - 1
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r7
        .align  16
@l:     STR     r1, r4
        INCWR   r4
        UNEXT   @l
        RET
; T-ROW ( row -- ), G-ROW ( row -- ): a row of blocks text, graphics
        HEAD    w_trow, 0, "T-ROW", 5, 0, 0
        MOVR    r1, T
        DROP
        MOVI2   r0, 0
        B       A, layer_row
        HEAD    w_grow, 0, "G-ROW", 5, 0, 0
        MOVR    r1, T
        DROP
        MOVI2   r0, 1
        B       A, layer_row
; T-COL ( col -- ), G-COL ( col -- ): a column of blocks text, graphics
        HEAD    w_tcol, w_vrate, "T-COL", 5, 0, 0
        MOVR    r2, T
        DROP
        MOVI2   r0, 0
        B       A, layer_col
        HEAD    w_gcol, 0, "G-COL", 5, 0, 0
        MOVR    r2, T
        DROP
        MOVI2   r0, 1
        B       A, layer_col
; T-XY ( col row -- ), G-XY ( col row -- ): one 8 x 8 block text, graphics (col row
; as AT-XY)
        HEAD    w_txy, 0, "T-XY", 4, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r2, T
        DROP
        MOVI2   r0, 0
        B       A, layer_cell
        HEAD    w_gxy, w_jiffies, "G-XY", 4, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r2, T
        DROP
        MOVI2   r0, 1
        B       A, layer_cell
; TEXT ( -- ), GRAPHIC ( -- ): every block text, graphics
        HEAD    w_text, 0, "TEXT", 4, 0, 0
        MOVI2   r0, 0
        B       A, layer_all
        HEAD    w_graphic, w_txy, "GRAPHIC", 7, 0, 0
        MOVI2   r0, 1
        B       A, layer_all
; T-WINDOW ( top rows -- ): a stripe of text: rows top .. top + rows - 1 text and the
; text window (TEXT-WINDOW: then blank, the cursor at its top), every other row
; graphics
        HEAD    w_twindow, w_clock, "T-WINDOW", 8, 0, 0
        CALL    w_twin
        LDR3    r8, r30, G_WTOP
        LDR3    r9, r30, G_WROWS
        ADD2    r9, r8                  ; the row below the stripe
        MOVI2   r11, 59
@l:     MOV2    r1, r11
        MOVI2   r0, 1
        CMP2    r1, r8
        B       LO, @g
        CMP2    r1, r9
        B       HS, @g
        MOVI2   r0, 0
@g:     CALL    layer_row
        NEXT    r11, @l
        RET
; T! ( c row col ink paper -- ): the character c into the text at row, col, in the
; colours ink (foreground) and paper (background), the font, the LAYER, BLINK of COLOURS
        HEAD    w_tstore, 0, "T!", 2, 0, 0
        MOVR    r5, T                   ; paper
        DROP
        MOVR    r6, T                   ; ink
        DROP
        MOVR    r7, T                   ; col
        DROP
        MOVR    r8, T                   ; row
        DROP
        MOVR    r9, T                   ; c
        DROP
        CMPI2   r7, 80
        B       HS, @ret
        CMPI2   r8, 60
        B       HS, @ret
        MOVI2   r2, 24
        LSL2    r9, r2
        LSR2    r9, r2                  ; byte 0: the code
        LSL2    r6, r2                  ; byte 3: the ink
        OR2     r9, r6
        LSL2    r5, r2
        MOVI2   r2, 8
        LSR2    r5, r2                  ; byte 2: the paper
        OR2     r9, r5
        LDR3    r1, r30, G_COLOURS      ; byte 1: the font
        MOVI2   r2, 16
        LSL2    r1, r2
        MOVI2   r2, 24
        LSR2    r1, r2
        MOVI2   r2, 8
        LSL2    r1, r2
        OR2     r9, r1
        MOV2    r1, r8
        CALL    text_row
        CALL    row_addr
        MOVI2   r2, 2
        LSL2    r7, r2
        ADD2    r0, r7
        STR     r9, r0
@ret:   RET
; COLOURS ( -- a ): the colours EMIT and T! write in: the text cell's bytes 1 .. 3,
; font + LAYER (bits 13..12) + BLINK (bit 15), paper << 16, ink << 24
        GLOBV   w_colours, w_breakms, "COLOURS", 7, G_COLOURS
; BLINK ( -- ), -BLINK ( -- ): what EMIT and T! write from now on blinks, does not
; (bit 15 of COLOURS)
        HEAD    w_blink, 0, "BLINK", 5, 0, 0
        LDR3    r1, r30, G_COLOURS
        LDA     r2, BLINK
        OR2     r1, r2
        STR3    r1, r30, G_COLOURS
        RET
        HEAD    w_noblink, 0, "-BLINK", 6, 0, 0
        LDR3    r1, r30, G_COLOURS
        LDA     r2, BLINK
        OR2     r1, r2
        XOR2    r1, r2                  ; the bit set, then cleared
        STR3    r1, r30, G_COLOURS
        RET
; LAYER! ( n -- ): what EMIT and T! write from now on has the LAYER n (bits 13..12 of
; COLOURS): 0 text alone (at the start), 1 graphics alone (the text is there, unseen),
; 2 the graphics over the text (by their alpha), 3 the ink over the graphics
        HEAD    w_layer, w_twindow, "LAYER!", 6, 0, 0
        MOVI2   r1, 3
        AND2    T, r1
        MOVI2   r1, 12
        LSL2    T, r1
        LDR3    r1, r30, G_COLOURS
        LDA     r2, LAYERS
        OR2     r1, r2
        XOR2    r1, r2                  ; the bits set, then cleared
        OR2     r1, T
        STR3    r1, r30, G_COLOURS
        DROP
        RET
; LAYER@ ( -- n ): the LAYER of COLOURS (LAYER!)
        HEAD    w_layerat, w_blink, "LAYER@", 6, 0, 0
        DUP
        LDR3    T, r30, G_COLOURS
        LSRI    12
        MOVI2   r1, 3
        AND2    T, r1
        RET
; LAYER-XY@ ( col row -- n ): the LAYER of one 8 x 8 block (0 outside the screen)
        HEAD    w_layerxyat, 0, "LAYER-XY@", 9, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r2, T
        MOVI2   T, 0
        CMPI2   r1, 60                  ; unsigned: also below 0
        B       HS, @ret
        CMPI2   r2, 80
        B       HS, @ret
        MOV2    r5, r2
        CALL    text_row
        CALL    row_addr
        MOVI2   r2, 2
        LSL2    r5, r2
        ADD2    r0, r5
        LDR     T, r0
        LSRI    12
        MOVI2   r1, 3
        AND2    T, r1
@ret:   RET
; LAYER-XY! ( n col row -- ): one 8 x 8 block (col row as AT-XY) gets the LAYER n, its
; character stays
        HEAD    w_layerxy, w_twin, "LAYER-XY!", 9, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r2, T
        DROP
        MOVI2   r0, 3
        AND2    r0, T
        DROP
        B       A, layer_cell
; LAYER-ALL ( n -- ): every block gets the LAYER n
        HEAD    w_layerall, w_guixt, "LAYER-ALL", 9, 0, 0
        MOVI2   r0, 3
        AND2    r0, T
        DROP
        B       A, layer_all
; BLINK-RATE@ ( -- n ): the frames blinking characters are shown, then hidden (BLINK-RATE!)
        HEAD    w_blinkrateat, w_clg, "BLINK-RATE@", 11, 0, 0
        DUP
        LDR3    r2, r30, G_VIDEO
        LDR3    T, r2, V_BLINK
        MOVI2   r1, 63                  ; without bit 8, HIDDEN
        AND2    T, r1
        RET
; BLINK-RATE! ( n -- ): blinking characters shown for n frames, then hidden for n
; (the video unit's BLINK, 0 .. 63; 30 after the FPGA is loaded: once a second;
; 0: they do not blink)
        HEAD    w_blinkrate, 0, "BLINK-RATE!", 11, 0, 0
        MOVR    r1, T
        DROP
        MOVI2   r2, 63
        AND2    r1, r2
        LDR3    r2, r30, G_VIDEO
        STR3    r1, r2, V_BLINK
        RET
; P! ( x y colour -- ): a pixel
        HEAD    w_pixstore, w_layer, "P!", 2, 0, 0
        MOVR    r7, T
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        B       A, plot
; P@ ( x y -- colour ): a pixel's colour (0 outside the screen)
        HEAD    w_pixfetch, w_layerat, "P@", 2, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r0, T
        CALL    pix_addr
        MOVI2   T, 0
        CMPI2   r3, 0
        B       NE, @ret
        LDRB    T, r2
@ret:   RET
; P-HLINE ( x0 x1 y colour -- ): a horizontal line from x0 to x1 (either way round)
        HEAD    w_phline, 0, "P-HLINE", 7, 0, 0
        MOVR    r7, T
        DROP
        MOVR    r1, T                   ; y
        DROP
        MOVR    r9, T                   ; x1
        DROP
        MOVR    r8, T                   ; x0
        DROP
        MOV2    r10, r8
        MIN2    r8, r9                  ; r8 the left end ...
        MAX2    r9, r10                 ; ... r9 the right end
        MOVI2   r10, 0
        MAX2    r8, r10                 ; cut to 0 .. 639
        MOVI2   r10, 5
        MOVI2   r11, 7
        LSL2    r10, r11
        DECR    r10
        MIN2    r9, r10
        CMP2    r8, r9
        B       GT, @ret                ; all of it outside
        MOV2    r0, r8
        CALL    pix_addr
        CMPI2   r3, 0
        B       NE, @ret                ; y outside
        SUB3    r11, r9, r8
@l:     STRB    r7, r2
        INCR    r2
        NEXT    r11, @l
@ret:   RET
; P-VLINE ( x y0 y1 colour -- ): a vertical line from y0 to y1 (either way round)
        HEAD    w_pvline, w_phline, "P-VLINE", 7, 0, 0
        MOVR    r7, T
        DROP
        MOVR    r9, T                   ; y1
        DROP
        MOVR    r8, T                   ; y0
        DROP
        MOVR    r0, T                   ; x
        DROP
        MOV2    r10, r8
        MIN2    r8, r9                  ; r8 the top ...
        MAX2    r9, r10                 ; ... r9 the bottom
        MOVI2   r10, 0
        MAX2    r8, r10                 ; cut to 0 .. 479
        MOVI2   r10, 15
        MOVI2   r11, 5
        LSL2    r10, r11
        DECR    r10
        MIN2    r9, r10
        CMP2    r8, r9
        B       GT, @ret                ; all of it outside
        MOV2    r1, r8
        CALL    pix_addr
        CMPI2   r3, 0
        B       NE, @ret                ; x outside
        SUB3    r11, r9, r8
        MOVI2   r12, 5
        MOVI2   r10, 7
        LSL2    r12, r10                ; 640: the next line
@l:     STRB    r7, r2
        ADD2    r2, r12
        NEXT    r11, @l
@ret:   RET
; P-LINE ( x0 y0 x1 y1 colour -- ): a line from x0 y0 to x1 y1 (Bresenham), the
; pixels outside the screen left out
        HEAD    w_pline, w_days, "P-LINE", 6, 0, 0
        MOVR    r7, T
        DROP
        MOVR    r17, T                  ; y1
        DROP
        MOVR    r16, T                  ; x1
        DROP
        MOVR    r15, T                  ; y0: y
        DROP
        MOVR    r14, T                  ; x0: x
        DROP
        SUB3    r18, r16, r14
        ABS     r18, r18                ; dx = |x1 - x0|
        SUB3    r19, r17, r15
        ABS     r19, r19
        MOVI2   r0, 0
        SUB3    r19, r0, r19            ; dy = -|y1 - y0|
        MOVI2   r20, 1                  ; sx
        CMP2    r14, r16
        B       LT, @sx
        MOVI2   r20, -1
@sx:    MOVI2   r21, 1                  ; sy
        CMP2    r15, r17
        B       LT, @sy
        MOVI2   r21, -1
@sy:    ADD3    r22, r18, r19           ; err = dx + dy
@l:     MOV2    r0, r14
        MOV2    r1, r15
        CALL    plot
        CMP2    r14, r16
        B       NE, @go
        CMP2    r15, r17
        B       EQ, @ret                ; at the end
@go:    ADD3    r23, r22, r22           ; e2 = 2 err
        CMP2    r23, r19
        B       LT, @y
        ADD2    r22, r19                ; e2 >= dy: a step in x
        ADD2    r14, r20
@y:     CMP2    r23, r18
        B       GT, @l
        ADD2    r22, r18                ; e2 <= dx: a step in y
        ADD2    r15, r21
        B       A, @l
@ret:   RET
; SCREEN-SAVE ( a -- ): the whole screen into 19,224 bytes at a: the text (60 rows of
; 80 cells with their LAYERs, as they are in the memory: 19,200 bytes), the text
; window with its scroll, the cursor, the colours (24). SCREEN-RESTORE ( a -- ) puts
; it all back: a program can take the screen and leave it as it found it (EDIT).
        HEAD    w_scrsave, w_grow, "SCREEN-SAVE", 11, 0, 0
        MOVR    r0, T
        DROP
        MOVI2   r4, TEXT >> 16
        MOVI2   r2, 16
        LSL2    r4, r2
        LDA     r7, 60 * 80 - 1
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r7
        .align  16
@t:     LDR     r1, r4
        STR     r1, r0
        INCWR   r4
        INCWR   r0
        UNEXT   @t
        LDR3    r1, r30, G_WTOP
        STR3    r1, r0, 0
        LDR3    r1, r30, G_WROWS
        STR3    r1, r0, 4
        LDR3    r1, r30, G_WOFF
        STR3    r1, r0, 8
        LDR3    r1, r30, G_COL
        STR3    r1, r0, 12
        LDR3    r1, r30, G_ROW
        STR3    r1, r0, 16
        LDR3    r1, r30, G_COLOURS
        STR3    r1, r0, 20
        RET
        HEAD    w_scrrestore, w_millis, "SCREEN-RESTORE", 14, 0, 0
        MOVR    r0, T
        DROP
        MOVI2   r4, TEXT >> 16
        MOVI2   r2, 16
        LSL2    r4, r2
        LDA     r7, 60 * 80 - 1
        PUSH                            ; the count in R: UNEXT, no tick to jump back
        MOV2    R, r7
        .align  16
@t:     LDR     r1, r0
        STR     r1, r4
        INCWR   r4
        INCWR   r0
        UNEXT   @t
        LDR3    r1, r0, 0
        STR3    r1, r30, G_WTOP
        LDR3    r1, r0, 4
        STR3    r1, r30, G_WROWS
        LDR3    r1, r0, 8
        STR3    r1, r30, G_WOFF
        LDR3    r1, r0, 12
        STR3    r1, r30, G_COL
        LDR3    r1, r0, 16
        STR3    r1, r30, G_ROW
        LDR3    r1, r0, 20
        STR3    r1, r30, G_COLOURS
        MOVI2   r1, 0
        STR3    r1, r30, G_CURSOR
        B       A, set_scroll
; @chain FORTH
        HEAD    w_accept, w_lesseq, "ACCEPT", 6, 0, 0
        OVER                            ; ( a n -- n' ): a line, edited with BS
        ADD
        OVER                            ; ( a end p )
@loop:  CALL    w_key                   ; ( a end p c )
@got:   CMPI2   T, 27
        B       EQ, @esc
        CMPI2   T, 13
        B       EQ, @cr
        CMPI2   T, 10
        B       EQ, @lf
        MOVI2   r0, 0
        STR3    r0, r30, G_CRLF
        CMPI2   T, 8
        B       EQ, @bs
        CMPI2   T, 127
        B       EQ, @bs
        CMPI2   T, 3                    ; Ctrl-C: no line (THROW -28)
        B       EQ, brk_throw
        CMPI2   T, ' '
        B       LO, @drop               ; other control codes
        LDR3    r0, PSP, 4              ; the end
        CMP2    S, r0
        B       HS, @drop               ; full
        STRB    T, S
        INCR    S
        CALL    w_emit                  ; the echo
        B       A, @loop
@drop:  DROP
        B       A, @loop
@esc:   DROP                            ; an escape sequence (a function key, an
        CALL    w_key                   ; arrow): left out
        CMPI2   T, '['
        B       EQ, @csi
        CMPI2   T, 'O'
        B       NE, @got                ; ESC alone: what follows counts
        DROP
        CALL    w_key                   ; ESC O x
        B       A, @drop
@csi:   DROP                            ; ESC [ parameters, then a final byte
        CALL    w_key                   ; ($40 .. $7E)
        CMPI2   T, $40
        B       LO, @csi
        B       A, @drop
@bs:    DROP                            ; ( a end p )
        LDR3    r0, PSP, 4              ; a
        CMP2    T, r0
        B       LS, @loop
        DEC
        PUSHL   8
        CALL    w_emit
        PUSHL   ' '
        CALL    w_emit
        PUSHL   8
        CALL    w_emit
        B       A, @loop
@lf:    LDR3    r0, r30, G_CRLF         ; the LF of a CR LF: nothing
        CMPI2   r0, 0
        MOVI2   r0, 0
        STR3    r0, r30, G_CRLF
        B       NE, @drop
        B       A, @end
@cr:    MOVI2   r0, 1
        STR3    r0, r30, G_CRLF
@end:   DROP                            ; ( a end p )
        NIP
        SWAP
        SUB                             ; p - a
        B       A, w_cr                 ; the output starts on the next line

; ---------------------------------------------------------------- numbers out
        HEAD    w_hold, w_bl, "HOLD", 4, 0, 0
        LDR3    r0, r31, U_HLD          ; ( c -- )
        DECR    r0
        STRB    T, r0
        STR3    r0, r31, U_HLD
        DROP
        RET
        HEAD    w_lessnum, w_fetch, "<#", 2, 0, 0
        LDR3    r0, r31, U_HOLD
        STR3    r0, r31, U_HLD
        RET
        HEAD    w_sharp, w_key, "#", 1, 0, 0
        MOVR    r1, T                   ; ( ud -- ud' ): one digit
        DROP
        MOVR    r0, T
        LDR3    r2, r31, U_BASE
        CALL    udiv
        MOVR    T, r0
        DUP
        MOVR    T, r1
        CMPI2   r3, 10
        B       LO, @d
        ADDI2   r3, 7
@d:     ADDI2   r3, '0'
        LDR3    r4, r31, U_HLD
        DECR    r4
        STRB    r3, r4
        STR3    r4, r31, U_HLD
        RET
        HEAD    w_sharps, w_upfetch, "#S", 2, 0, 0
@l:     CALL    w_sharp
        OVER
        OVER
        OR
        DROP
        B       NE, @l
        RET
        HEAD    w_numgreater, w_hex, "#>", 2, 0, 0
        LDR3    r0, r31, U_HLD          ; ( ud -- a n )
        LDR3    r1, r31, U_HOLD
        MOV2    S, r0
        SUB3    T, r1, r0
        RET
        HEAD    w_sign, w_cfetch, "SIGN", 4, 0, 0
        CMPI2   T, 0
        DROP
        B       GE, @r
        PUSHL   '-'
        B       A, w_hold
@r:     RET
        HEAD    w_dot, w_space, ".", 1, 0, 0
        DUP
        ABS
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        ROT
        CALL    w_sign
        CALL    w_numgreater
        CALL    w_type
        B       A, w_space
        HEAD    w_udot, w_sign, "U.", 2, 0, 0
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        CALL    w_numgreater
        CALL    w_type
        B       A, w_space
        HEAD    w_dotr, w_dless, ".R", 2, 0, 0
        PUSH                            ; ( n w -- )
        DROP
        DUP
        ABS
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        ROT
        CALL    w_sign
        CALL    w_numgreater
        DUP
        POP
        OVER
        SUB
        CALL    w_spaces
        B       A, w_type
        HEAD    w_udotr, w_rbit, "U.R", 3, 0, 0
        PUSH                            ; ( u w -- )
        DROP
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        CALL    w_numgreater
        DUP
        POP
        OVER
        SUB
        CALL    w_spaces
        B       A, w_type
        HEAD    w_question, w_atxy, "?", 1, 0, 0
        LDR     T, T
        B       A, w_dot
; hexdot ( u -- ): 8 hex digits
hexdot: LDR3    r0, r31, U_BASE
        DUP
        MOVR    T, r0
        PUSH
        DROP
        MOVI2   r0, 16
        STR3    r0, r31, U_BASE
        PUSHL   0
        CALL    w_lessnum
        .rept   8
        CALL    w_sharp
        .endr
        CALL    w_numgreater
        CALL    w_type
        DUP
        POP
        STR3    T, r31, U_BASE
        DROP
        RET
        HEAD    w_dots, w_numgreater, ".S", 2, 0, 0
        CALL    w_depth                 ; ( -- ): the stack, bottom first
        PUSHL   '['
        CALL    w_emit
        DUP
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        CALL    w_numgreater
        CALL    w_type
        PUSHL   ']'
        CALL    w_emit
        CALL    w_space
        CMPI2   T, 0
        B       LE, @none
        PUSH
        DROP                            ; R: the count
@l:     DECR    R
        DUP
        MOVR    T, R
        CALL    w_pick
        CALL    w_dot
        CMPI2   R, 0
        B       NE, @l
        DUP
        POP
@none:  DROP
        RET
        HEAD    w_dump, w_sharps, "DUMP", 4, 0, 0
        CALL    need2
        LDR3    r0, r31, U_BASE         ; ( a n -- ): bytes in hex
        DUP
        MOVR    T, r0
        PUSH
        DROP
        MOVI2   r0, 16
        STR3    r0, r31, U_BASE
@line:  CMPI2   T, 0
        B       LE, @end
        CALL    w_cr
        OVER
        PUSHL   9
        CALL    w_udotr
        PUSHL   0                       ; ( a n j )
@byte:  CMPI2   T, 16
        B       GE, @next
        CMP                             ; n - j
        B       LE, @next
        DUP
        LDR3    r0, PSP, 8              ; a
        ADDR    T, r0
        LDRB    T, T
        PUSHL   3
        CALL    w_udotr
        INC
        B       A, @byte
@next:  DROP
        PUSHL   16
        SUB
        SWAP
        ADDI2   T, 16
        SWAP
        B       A, @line
@end:   DROP
        DROP
        DUP
        POP
        STR3    T, r31, U_BASE
        DROP
        B       A, w_cr

; ---------------------------------------------------------------- numbers in
; NUMBER? ( a n -- x -1 | 0 ): a number in BASE, with - in front, $ # % for hex,
; decimal, binary, or a character as 'c'
        HEAD    w_number, w_align, "NUMBER?", 7, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r0, T
        LDR3    r2, r31, U_BASE
        MOVI2   r3, 0                   ; negative?
        MOVI2   r5, 0                   ; the value
        CMPI2   r1, 0
        B       EQ, @fail
        CMPI2   r1, 3                   ; 'c'
        B       NE, @pre
        LDRB    r4, r0
        CMPI2   r4, 39
        B       NE, @pre
        LDRB3   r4, r0, 2
        CMPI2   r4, 39
        B       NE, @pre
        LDRB3   r5, r0, 1
        B       A, @ok
@pre:   LDRB    r4, r0
        CMPI2   r4, '$'
        B       NE, @p1
        MOVI2   r2, 16
        B       A, @skip
@p1:    CMPI2   r4, '#'
        B       NE, @p2
        MOVI2   r2, 10
        B       A, @skip
@p2:    CMPI2   r4, '%'
        B       NE, @sign
        MOVI2   r2, 2
@skip:  INCR    r0
        DECR    r1
        B       EQ, @fail
@sign:  LDRB    r4, r0
        CMPI2   r4, '-'
        B       NE, @dig
        MOVI2   r3, 1
        INCR    r0
        DECR    r1
        B       EQ, @fail
@dig:   LDRB    r4, r0
        CMPI2   r4, '0'
        B       LO, @fail
        CMPI2   r4, '9'
        B       HI, @alpha
        ADDI2   r4, -'0'
        B       A, @have
@alpha: CMPI2   r4, 'a'
        B       LO, @up
        ADDI2   r4, -32
@up:    CMPI2   r4, 'A'
        B       LO, @fail
        ADDI2   r4, -55
@have:  CMP2    r4, r2
        B       HS, @fail
        MOV2    r6, T                   ; r5 = r5 * base + digit
        MOV2    r7, S
        MOV2    T, r5
        MOV2    S, r2
        MUL
        MOV2    r5, T
        MOV2    T, r6
        MOV2    S, r7
        ADD2    r5, r4
        INCR    r0
        DECR    r1
        B       NE, @dig
@ok:    CMPI2   r3, 0
        B       EQ, @pos
        MOVI2   r6, 0
        SUB3    r5, r6, r5
@pos:   MOVR    T, r5
        PUSHL   -1
        RET
@fail:  MOVI2   T, 0
        RET

; ---------------------------------------------------------------- parsing
        HEAD    w_parsename, w_question, "PARSE-NAME", 10, 0, 0
        LDR3    r0, r31, U_SOURCE       ; ( -- a n ): the next word (0 at the end)
        LDR3    r1, r31, U_NSOURCE
        LDR3    r2, r31, U_IN
@skip:  CMP2    r2, r1
        B       HS, @end0
        LDRB3   r3, r0, r2
        CMPI2   r3, ' '
        B       HI, @word
        INCR    r2
        B       A, @skip
@word:  MOV2    r4, r2
@scan:  INCR    r2
        CMP2    r2, r1
        B       HS, @end
        LDRB3   r3, r0, r2
        CMPI2   r3, ' '
        B       HI, @scan
        SUB3    r5, r2, r4
        INCR    r2                      ; past the space
        B       A, @set
@end:   SUB3    r5, r2, r4
        B       A, @set
@end0:  MOV2    r4, r2
        MOVI2   r5, 0
@set:   STR3    r2, r31, U_IN
        ADD2    r4, r0
        DUP
        MOVR    T, r4
        DUP
        MOVR    T, r5
        RET
        HEAD    w_parse, w_pause, "PARSE", 5, 0, 0
        MOVR    r6, T                   ; ( c -- a n ): up to c (or the end)
        LDR3    r0, r31, U_SOURCE
        LDR3    r1, r31, U_NSOURCE
        LDR3    r2, r31, U_IN
        MOV2    r4, r2
@scan:  CMP2    r2, r1
        B       HS, @end
        LDRB3   r3, r0, r2
        CMP2    r3, r6
        B       EQ, @found
        INCR    r2
        B       A, @scan
@found: SUB3    r5, r2, r4
        INCR    r2
        B       A, @set
@end:   SUB3    r5, r2, r4
@set:   STR3    r2, r31, U_IN
        ADD2    r4, r0
        MOVR    T, r4
        DUP
        MOVR    T, r5
        RET
        HEAD    w_word, w_parsename, "WORD", 4, 0, 0
        MOVR    r6, T                   ; ( c -- c-addr ): a counted string in 'WORD
        LDR3    r0, r31, U_SOURCE
        LDR3    r1, r31, U_NSOURCE
        LDR3    r2, r31, U_IN
@skip:  CMP2    r2, r1                  ; c in front: skipped (BL: any control code)
        B       HS, @start
        ADD3    r3, r0, r2
        LDRB    r3, r3
        CMPI2   r6, ' '
        B       NE, @exact
        CMPI2   r3, ' '
        B       HI, @start
        B       A, @next
@exact: CMP2    r3, r6
        B       NE, @start
@next:  INCR    r2
        B       A, @skip
@start: MOV2    r4, r2
@scan:  CMP2    r2, r1
        B       HS, @end
        ADD3    r3, r0, r2
        LDRB    r3, r3
        CMPI2   r6, ' '
        B       NE, @ex2
        CMPI2   r3, ' '
        B       LS, @found
        B       A, @nx
@ex2:   CMP2    r3, r6
        B       EQ, @found
@nx:    INCR    r2
        B       A, @scan
@found: SUB3    r5, r2, r4
        INCR    r2
        B       A, @copy
@end:   SUB3    r5, r2, r4
@copy:  STR3    r2, r31, U_IN
        ADD2    r4, r0
        LDR3    r7, r31, U_WORD
        MOVI2   r8, 127
        ADDI2   r8, 127
        INCR    r8
        MINU2   r5, r8                  ; at most 255
        STRB    r5, r7
        MOV2    r8, r7
        INCR    r8
        MOV2    r9, r5
@cp:    CMPI2   r9, 0
        B       EQ, @cpe
        LDRB    r3, r4
        STRB    r3, r8
        INCR    r4
        INCR    r8
        DECR    r9
        B       A, @cp
@cpe:   MOVI2   r3, ' '
        STRB    r3, r8
        MOVR    T, r7
        RET
        HEAD    w_char, w_page, "CHAR", 4, 0, 0
        CALL    w_parsename
        DROP
        LDRB    T, T
        RET
        HEAD    w_paren, w_breakoff, "(", 1, F_IMMEDIATE, 0
        PUSHL   ')'
        CALL    w_parse
        DROP
        DROP
        RET
; // a line comment (as in C++): to the end of the line (in a block: of its 72
; characters; in a source of several lines, EVALUATE: up to the next LF or CR)
        HEAD    w_slashslash, w_wake, "//", 2, F_IMMEDIATE, 0
        LDR3    r0, r30, G_BLK          ; LOADing a block: to the end of its line
        CMPI2   r0, 0
        B       NE, @blk
        LDR3    r0, r31, U_SOURCE       ; else: past the next LF or CR, or to the
        LDR3    r1, r31, U_NSOURCE      ; end of the source
        LDR3    r2, r31, U_IN
@s:     CMP2    r2, r1
        B       HS, @e
        LDRB3   r3, r0, r2
        INCR    r2
        CMPI2   r3, 13
        B       HI, @s
        B       EQ, @e
        CMPI2   r3, 10
        B       NE, @s
@e:     STR3    r2, r31, U_IN
        RET
@blk:   LDR3    r0, r31, U_IN           ; to the next multiple of SRC_COLS
        ADDI2   r0, SRC_COLS - 1
        MOVI2   r1, 0
        MOVI2   r2, SRC_COLS
        CALL    udiv
        MOVI2   r1, 6                   ; * 72 = * 64 + * 8
        LSL3    r2, r0, r1
        MOVI2   r1, 3
        LSL3    r3, r0, r1
        ADD3    r0, r2, r3
        STR3    r0, r31, U_IN
        RET
; /* a comment (as in C) up to */, over lines: in a block or EVALUATE up to the
; source's end at most; at the terminal it reads the next lines until the */ comes
        HEAD    w_slashstar, w_accept, "/*", 2, F_IMMEDIATE, 0
@scan:  LDR3    r0, r31, U_SOURCE
        LDR3    r1, r31, U_NSOURCE
        LDR3    r2, r31, U_IN
@l:     MOV2    r3, r2
        INCR    r3
        CMP2    r3, r1                  ; two characters left?
        B       HS, @end
        ADD3    r3, r0, r2
        LDRB    r4, r3
        INCR    r2
        CMPI2   r4, '*'
        B       NE, @l
        LDRB3   r4, r3, 1
        CMPI2   r4, '/'
        B       NE, @l
        INCR    r2                      ; past the */
        STR3    r2, r31, U_IN
        RET
@end:   STR3    r1, r31, U_IN           ; the source is over
        LDR3    r0, r31, U_SOURCEID
        CMPI2   r0, 0
        B       NE, @r                  ; not the terminal: the comment ends here
        CALL    w_cr
        CALL    refill                  ; the terminal: its next line
        B       A, @scan
@r:     RET
; refill: the next line from the terminal into the TIB, the source
refill: LDR3    r0, r31, U_TIB
        STR3    r0, r31, U_SOURCE
        DUP
        MOVR    T, r0
        PUSHL   OP_TIB_SIZE
        CALL    w_accept
        STR3    T, r31, U_NSOURCE
        STR3    T, r31, U_NTIB
        DROP
        MOVI2   r0, 0
        STR3    r0, r31, U_IN
        RET
        HEAD    w_dotparen, w_dump, ".(", 2, F_IMMEDIATE, 0
        PUSHL   ')'
        CALL    w_parse
        B       A, w_type

; ---------------------------------------------------------------- finding words
; A word list is NTHREADS cells, each the newest word of one thread; a name can only be
; in the thread its hash says, so only that one is searched.
; name_thread: the name of r1 characters at r0: r14 = 4 * its thread, the cell's offset in
; a word list. The thread is (length + first + last character) mod 32: the same for
; capitals and small letters (they are 32 apart). tools/heads.py works it out the same way
; for the kernel's words. r4 is used
name_thread:
        MOVI2   r14, 0
        CMPI2   r1, 0
        B       EQ, @r                  ; no name
        LDRB    r14, r0
        ADD2    r14, r1
        ADD3    r4, r0, r1
        LDRB3   r4, r4, -1
        ADD2    r14, r4
        MOVI2   r4, NTHREADS - 1
        AND2    r14, r4
        ADD2    r14, r14
        ADD2    r14, r14
@r:     RET
; (FIND) ( a n -- a n 0 | xt h -1 ): the word named a n in the search order, then in
; ROOT (always searched last: FORTH, ONLY, ALSO, ORDER, ... are found whatever the
; order is); h is its header cell. Names are compared without case (they are kept in
; capitals).
        HEAD    w_sfind, w_cr, "(FIND)", 6, 0, 0
        MOVR    r1, T
        MOV2    r0, S
        CALL    name_thread
        LDR3    r9, r31, U_NORDER
        MOV2    r8, r31
        ADDI2   r8, U_CONTEXT
        MOVI2   r12, 1                  ; ROOT still to be searched
        LDA     r11, H_LINK_MASK
        MOVI2   r15, H_LEN_SHIFT
sf_wl:  CMPI2   r9, 0
        B       EQ, sf_root
        LDR     r2, r8
sf_th:  ADD2    r2, r14
        LDR     r2, r2                  ; the newest word of the name's thread
        CMPI2   r2, 0
        B       A, sf_w
sf_link:
        AND3    r2, r3, r11             ; the next older word (Z: none)
sf_w:   B       EQ, sf_nextwl
        LDR3    r3, r2, -4              ; its header cell
        LSR3    r4, r3, r15
        CMP2    r4, r1
        B       NE, sf_link
        MOVI2   r4, F_HIDDEN
        AND2    r4, r3
        B       NE, sf_link
        SUB3    r5, r2, r1              ; its name
        ADDI2   r5, -4
        MOV2    r6, r0
        MOV2    r7, r1
sf_c:   LDRB    r4, r5
        LDRB    r10, r6
        CMPI2   r10, 'a'
        B       LO, sf_f
        CMPI2   r10, 'z'
        B       HI, sf_f
        ADDI2   r10, -32
sf_f:   CMP2    r4, r10
        B       NE, sf_link
        INCR    r5
        INCR    r6
        DECR    r7
        B       NE, sf_c
        MOV2    S, r2                   ; found
        MOVR    T, r3
        PUSHL   -1
        RET
sf_nextwl:
        INCWR   r8
        DECR    r9
        B       A, sf_wl
sf_root:
        CMPI2   r12, 0                  ; the order searched: now ROOT, once
        B       EQ, sf_none
        MOVI2   r12, 0
        MOVI2   r9, 1                   ; one word list: sf_nextwl ends it
        LDA     r2, WL_ROOT
        B       A, sf_th
sf_none:
        PUSHL   0
        RET
; (SEARCH) ( a n wid -- a n 0 | xt h -1 ): the word named a n in the word list wid
; only (not the search order, not ROOT): SEARCH-WORDLIST
        HEAD    w_search, w_char, "(SEARCH)", 8, 0, 0
        MOVR    r2, T                   ; wid
        DROP
        MOVR    r1, T
        MOV2    r0, S
        CALL    name_thread
        MOVI2   r9, 1                   ; one word list, no ROOT after it
        MOVI2   r12, 0
        LDA     r11, H_LINK_MASK
        MOVI2   r15, H_LEN_SHIFT
        B       A, sf_th
        HEAD    w_find, w_keyq, "FIND", 4, 0, 0
        DUP                             ; ( c-addr -- c-addr 0 | xt 1 | xt -1 )
        CALL    w_count
        CALL    w_sfind
        CMPI2   T, 0
        B       EQ, @no
        DROP                            ; ( c xt h )
        MOVI2   r0, F_IMMEDIATE
        ANDR    T, r0
        B       NE, @imm
        MOVI2   T, -1
        B       A, @r
@imm:   MOVI2   T, 1
@r:     ROT
        DROP
        RET
@no:    NIP
        NIP
        RET
        HEAD    w_tick, w_toin, "'", 1, 0, 0
        CALL    w_parsename             ; ( "name" -- xt )
        CALL    w_sfind
        CMPI2   T, 0
        B       EQ, undefined
        DROP
        DROP
        RET
; undefined ( a n 0 -- ): THROW -13 about the word a n (-16: no word)
undefined:
        DROP
        STR3    T, r30, G_ERRLEN
        CMPI2   T, 0
        DROP
        STR3    T, r30, G_ERRADDR
        MOVI2   T, -16
        B       EQ, w_throw
        MOVI2   T, -13
        B       A, w_throw
; @chain ROOT
        HEAD    w_words, 0, "WORDS", 5, 0, 0
; newest first: from the threads always the word with the highest address
        LDR3    r0, r31, U_CONTEXT      ; the first word list of the search order
        MOVI2   r1, NTHREADS
@c:     LDR     r2, r0                  ; a copy of its cells on the stack: where each
        DUP                             ; thread goes on
        MOVR    T, r2
        INCWR   r0
        DECR    r1
        B       NE, @c
        DUP                             ; ( .. xt ): S (not used) and T in registers, the
        DUP                             ; copy at PSP + 4 ..
        MOVI2   r1, 0
        MOVR    T, r1
        PUSH                            ; R: the column
@l:     MOV2    r0, PSP                 ; r1: the highest xt, r2: its cell
        MOVI2   r1, 0
        MOVI2   r3, NTHREADS
@m:     INCWR   r0
        LDR     r4, r0
        CMP2    r4, r1
        B       LS, @m1
        MOV2    r1, r4
        MOV2    r2, r0
@m1:    DECR    r3
        B       NE, @m
        CMPI2   r1, 0
        B       EQ, @end
        MOVR    T, r1
        LDR3    r0, T, -4
        LDA     r1, H_LINK_MASK
        AND3    r1, r0, r1
        STR     r1, r2                  ; its thread goes on with the next older word
        MOVI2   r1, H_LEN_SHIFT
        LSR3    r2, r0, r1              ; its length
        MOVI2   r1, F_HIDDEN
        AND2    r1, r0
        B       NE, @l
        ADD3    r3, R, r2
        INCR    r3
        CMPI2   r3, 79
        B       LE, @fit
        CALL    w_cr
        LDR3    r0, T, -4
        MOVI2   r1, H_LEN_SHIFT
        LSR3    r2, r0, r1
        MOV2    r3, r2
        INCR    r3
@fit:   MOV2    R, r3
        DUP
        SUB3    T, T, r2
        ADDI2   T, -4
        DUP
        MOVR    T, r2
        CALL    w_type
        CALL    w_space
        B       A, @l
@end:   POP                             ; (the column)
        MOVI2   r0, NTHREADS + 2
@d:     DROP
        DECR    r0
        B       NE, @d
        B       A, w_cr

; @chain FORTH
; ---------------------------------------------------------------- the interpreter
        HEAD    w_interpret, w_cstore, "INTERPRET", 9, 0, 0
@l:     CALL    w_parsename             ; ( a n )
        CMPI2   T, 0
        B       EQ, @done
        CALL    w_sfind
        CMPI2   T, 0
        DROP
        B       EQ, @num
        LDR3    r0, r31, U_STATE        ; ( xt h )
        CMPI2   r0, 0
        B       EQ, @exec
        MOVR    r1, T                   ; compiling
        MOVI2   r2, F_IMMEDIATE
        AND2    r1, r2
        B       NE, @exec2
        DROP
        CALL    w_compilecomma
        B       A, @l
@exec:  MOVR    r1, T                   ; interpreting
        MOVI2   r2, F_COMPILE
        AND2    r1, r2
        B       NE, @conly
@exec2: DROP
        CALL    w_execute
        B       A, @l
@conly: MOVR    r1, T                   ; a word only for compiling: its name
        MOVI2   r2, H_LEN_SHIFT
        LSR2    r1, r2
        MOV2    r3, S
        SUB2    r3, r1
        ADDI2   r3, -4
        STR3    r3, r30, G_ERRADDR
        STR3    r1, r30, G_ERRLEN
        MOVI2   T, -14
        B       A, w_throw
@num:   OVER                            ; ( a n )
        OVER
        CALL    w_number
        CMPI2   T, 0
        B       EQ, undefined
        DROP
        NIP
        NIP                             ; ( x )
        LDR3    r0, r31, U_STATE
        CMPI2   r0, 0
        B       EQ, @l
        MOVR    r6, T
        DROP
        CALL    c_lit
        B       A, @l
@done:  DROP
        DROP
        RET
        HEAD    w_evaluate, w_rfrom, "EVALUATE", 8, 0, 0
        LDR3    r0, r31, U_SOURCE       ; ( a n -- ): the source kept on the return stack
        LDR3    r1, r31, U_NSOURCE
        LDR3    r2, r31, U_IN
        LDR3    r3, r31, U_SOURCEID
        DUP
        MOVR    T, r0
        PUSH
        MOVR    T, r1
        PUSH
        MOVR    T, r2
        PUSH
        MOVR    T, r3
        PUSH
        DROP
        STR3    T, r31, U_NSOURCE
        DROP
        STR3    T, r31, U_SOURCE
        DROP
        MOVI2   r0, 0
        STR3    r0, r31, U_IN
        MOVI2   r0, -1
        STR3    r0, r31, U_SOURCEID
        PUSHL   w_interpret             ; caught: the source comes back after an error too
        CALL    w_catch                 ; ( 0 | code )
        CMPI2   T, 0
        B       EQ, @back
        LDR3    r0, r31, U_IN           ; where it was, for LOAD
        LDA     r1, LERR_EIN
        STR     r0, r1
@back:  DUP
        POP
        STR3    T, r31, U_SOURCEID
        POP
        STR3    T, r31, U_IN
        POP
        STR3    T, r31, U_NSOURCE
        POP
        STR3    T, r31, U_SOURCE
        DROP
        B       A, w_throw              ; the error on (0: none)

; ---------------------------------------------------------------- the heaps' checks
; heap_init: the FORTH heap (G_HEAP .. LISP-HEAP) empty: one free block over all of
; it. A block's header is its first 16 bytes: its size (the header too, a multiple of 16;
; bit 0: in use) and HEAP_MAGIC; ALLOCATE, FREE and RESIZE (editor.fs) do the rest. No
; block when the heap has no room (LISP-HEAP = G_HEAP). r0 .. r2; T kept
heap_init:
        LDR3    r0, r30, G_HEAP
        LDA     r1, LISP_HEAP
        LDR3    r1, r1, 0
        CMP2    r1, r0
        B       LS, @none               ; no room: no block
        SUB2    r1, r0                  ; the size: free (bit 0 clear)
        STR3    r1, r0, 0
        LDA     r2, HEAP_MAGIC
        STR3    r2, r0, 4
@none:  RET
; fheap_check: THROW -279 when the FORTH heap is in use: its first block is not one free
; block over all of it (FREE joins free neighbours, so an empty heap is always one block).
; r0, r1; T kept
fheap_check:
        LDR3    r0, r30, G_HEAP
        LDA     r1, LISP_HEAP
        LDR3    r1, r1, 0
        CMP2    r1, r0
        B       LS, @ok                 ; no room: nothing in it
        SUB2    r1, r0
        LDR3    r0, r0, 0
        CMP2    r0, r1
        B       NE, @used
@ok:    RET
@used:  LDA     r0, -279
        B       A, throw_r0
; lheap_check: THROW -274 when the Lisp heap is in use: L is not at its start
; (LISP-HEAP + 1) or HLIM not at its end (HEAP_END - 7: Scheme's HEAP-INIT sets it to
; its first space's end). r0 .. r2; T kept
lheap_check:
        DUP
        MOVR    T, L
        MOV2    r0, T
        MOVR    T, HLIM
        MOV2    r1, T
        DROP
        LDA     r2, LISP_HEAP
        LDR3    r2, r2, 0
        ADDI2   r2, 1
        CMP2    r0, r2
        B       NE, @used
        LDA     r2, HEAP_END - 7
        CMP2    r1, r2
        B       NE, @used
        RET
@used:  LDA     r0, -274
        B       A, throw_r0

; ---------------------------------------------------------------- CATCH and THROW
; CATCH ( xt -- 0 | n ) keeps a frame on the return stack: R (its return), S, T, PSP
; and the HANDLER before; HANDLER points at it. THROW goes back to it.
;   HANDLER + 4   the HANDLER before      + 8   PSP        + 12  T
;   HANDLER + 16  S                       + 20  the return address of CATCH
        HEAD    w_catch, w_hold, "CATCH", 5, 0, 0
        MOVR    r0, T                   ; the xt
        DROP
        PUSHS                           ; the return address into memory, R = S
        PUSH                            ; S into memory, R = T
        MOV2    r1, PSP
        DUP
        MOVR    T, r1
        PUSH                            ; T into memory, R = PSP
        DROP
        LDR3    r2, r31, U_HANDLER
        DUP
        MOVR    T, r2
        PUSH                            ; PSP into memory, R = the old HANDLER
        DROP
        PUSH                            ; the old HANDLER into memory
        MOV2    r3, RSP
        STR3    r3, r31, U_HANDLER
        DUP
        MOVR    T, r0
        PUSH
        DROP
        EXEC                            ; the xt
        LDR3    r1, r31, U_HANDLER      ; back without a THROW
        LDR3    r2, r1, 4
        STR3    r2, r31, U_HANDLER
        LDR3    R, r1, 20
        ADDI2   r1, 20
        MOV2    RSP, r1
        PUSHL   0
        RET
        HEAD    w_throw, w_catch, "THROW", 5, 0, 0
        CMPI2   T, 0                    ; ( n -- ): 0 does nothing
        B       NE, @t
        DROP
        RET
@t:     MOVR    r0, T
; throw_r0: THROW r0 (from the exceptions too)
throw_r0:
        MOV2    r1, ST                  ; in an interrupt (I = 1)?
        MOVI2   r2, 32
        AND2    r1, r2
        B       EQ, throw_prog
        ; an unexpected interrupt, an exception in a handler: every interrupt ended
        ; (EOI until none is in service), then out of it with RTI (I = bit 31 = 0: the
        ; task's stacks again), and its stacks empty
        LDR3    r1, r30, G_IRQC
@eoi:   LDR3    r2, r1, 12              ; ISR
        CMPI2   r2, 0
        B       EQ, @out
        STR3    r2, r1, 12              ; EOI
        B       A, @eoi
@out:   LDA     r1, throw_prog
        MOV2    R, r1
        RTI                             ; to throw_prog, I = 0, E = 1
throw_prog:
        MOVI2   r1, 0                   ; the break key works again
        STR3    r1, r31, U_NOBRK
        LDA     r1, I_S0
        MOV2    iPSP, r1
        LDA     r1, I_R0
        MOV2    iRSP, r1
        LDR3    r1, r31, U_HANDLER
        CMPI2   r1, 0
        B       EQ, @nocatch
        LDR3    r2, r1, 4
        STR3    r2, r31, U_HANDLER
        LDR3    r3, r1, 8
        MOV2    PSP, r3
        LDR3    T, r1, 12
        LDR3    S, r1, 16
        LDR3    R, r1, 20
        ADDI2   r1, 20
        MOV2    RSP, r1
        DUP
        MOVR    T, r0
        RET                             ; out of CATCH, with n
@nocatch:
        LDR3    r1, r31, U_R0           ; no CATCH: say it, and QUIT
        MOV2    RSP, r1
        LDR3    r1, r31, U_S0
        MOV2    PSP, r1
        SETE
        LDA     r1, OP_UP               ; a task but OPERATOR: it stops (STOP, for
        CMP2    r31, r1                 ; good; ACTIVATE starts it again)
        B       EQ, @say
@halt:  CALL    w_stop
        B       A, @halt
@say:   DUP
        MOVR    T, r0
        CALL    error_msg
        B       A, w_quit
        HEAD    w_abort, w_parse, "ABORT", 5, 0, 0
        PUSHL   -1
        B       A, w_throw

; .ERROR ( n -- ), error_msg: what THROW n means, a new line (-1: nothing)
        HEAD    w_doterror, w_interpret, ".ERROR", 6, 0, 0
error_msg:
        CMPI2   T, -1
        B       EQ, @silent
        CMPI2   T, -2
        B       NE, @n13
        LDR3    r0, r30, G_ABORTMSG     ; ABORT" ..."
        DUP
        MOVR    T, r0
        CALL    w_count
        CALL    w_type
        B       A, @end
@n13:   CMPI2   T, -13
        B       NE, @n14
        CALL    errword
        ZDOTQ   " ?"
        B       A, @end
@n14:   CMPI2   T, -14
        B       NE, @table
        CALL    errword
        ZDOTQ   " compile only"
        B       A, @end
@table: LDA     r0, errtab
@tl:    LDR     r1, r0
        CMPI2   r1, 0
        B       EQ, @unknown
        CMPR    T, r1
        B       EQ, @found
        ADDI2   r0, 8
        B       A, @tl
@found: LDR3    r1, r0, 4
        DUP
        MOVR    T, r1
        CALL    ztype
        B       A, @exc
@unknown:
        ZDOTQ   "error "
        DUP
        CALL    w_dot
@exc:   MOVI2   r0, -128                ; -256 .. -258: where
        ADD2    r0, r0
        CMPR    T, r0
        B       GT, @end
        ADDI2   r0, -2
        CMPR    T, r0
        B       LT, @end
        ZDOTQ   " at "
        LDR3    r0, r30, G_EXCPC
        DUP
        MOVR    T, r0
        CALL    hexdot
@end:   CALL    w_cr
@silent:
        DROP
        RET
; errword: the word an error is about
errword:
        LDR3    r0, r30, G_ERRADDR
        LDR3    r1, r30, G_ERRLEN
        DUP
        MOVR    T, r0
        DUP
        MOVR    T, r1
        B       A, w_type

; ---------------------------------------------------------------- QUIT
        HEAD    w_quit, w_2over, "QUIT", 4, 0, 0
        LDR3    r0, r31, U_R0           ; the return stack empty
        MOV2    RSP, r0
        MOVI2   r0, 0
        STR3    r0, r31, U_STATE
        STR3    r0, r31, U_SOURCEID
        STR3    r0, r31, U_HANDLER
        SETE
@line:  CALL    pins_clear              ; no LOAD runs: no buffer pinned
        MOVI2   r0, 0                   ; no block (BLK 0)
        STR3    r0, r30, G_BLK
        ZDOTQ   "> "                    ; the prompt
        CALL    refill                  ; a line into the TIB
        PUSHL   w_interpret
        CALL    w_catch
        CMPI2   T, 0
        B       NE, @err
        DROP
        LDR3    r0, r31, U_STATE
        CMPI2   r0, 0
        B       NE, @comp
        ZDOTQ   " ok"
        CALL    w_cr
        B       A, @line
@comp:  LDR3    r0, r30, G_COL          ; compiling: no " ok", and a new line only
        CMPI2   r0, 0                   ; when the line printed something (ACCEPT
        B       EQ, @line               ; has ended the echo with one)
        CALL    w_cr
        B       A, @line
@err:   CALL    error_msg
        LDR3    r0, r31, U_S0           ; the stack empty, interpreting
        MOV2    PSP, r0
        MOVI2   r0, 0
        STR3    r0, r31, U_STATE
        SETE
        B       A, @line
        HEAD    w_cold, w_base, "COLD", 4, 0, 0
        MOVI2   r14, 0                  ; no loader's row: the screen is cleared
        B       A, cold

; ---------------------------------------------------------------- defining words
; HEADER ( a n -- ): a header for the name a n, in CURRENT; HERE = its xt
        HEAD    w_header, w_slashslash, "HEADER", 6, 0, 0
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        CMPI2   r1, 0
        B       EQ, @noname
        CMPI2   r1, NAME_MAX
        B       GT, @long
        LDR3    r2, r31, U_DP
        ADD3    r3, r2, r1              ; the padding: -(HERE + n + 4) & 15
        ADDI2   r3, 4
        MOVI2   r4, 0
        SUB3    r3, r4, r3
        MOVI2   r4, 15
        AND2    r3, r4
        MOVI2   r4, 0
@pad:   CMPI2   r3, 0
        B       EQ, @name
        STRB    r4, r2
        INCR    r2
        DECR    r3
        B       A, @pad
@name:  MOV2    r5, r1
@n:     LDRB    r4, r0                  ; the name in capitals
        CMPI2   r4, 'a'
        B       LO, @s
        CMPI2   r4, 'z'
        B       HI, @s
        ADDI2   r4, -32
@s:     STRB    r4, r2
        INCR    r0
        INCR    r2
        DECR    r5
        B       NE, @n
        SUB3    r0, r2, r1              ; its thread in CURRENT
        CALL    name_thread
        LDR3    r6, r31, U_CURRENT
        ADD2    r6, r14
        LDR     r7, r6                  ; the header cell: the link and the length
        MOVI2   r4, H_LEN_SHIFT
        LSL3    r8, r1, r4
        OR2     r8, r7
        STR     r8, r2
        INCWR   r2                      ; the xt
        STR     r2, r6                  ; the newest word of its thread
        STR3    r2, r30, G_LAST
        STR3    r2, r31, U_DP
        MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        LDA     r1, PEEP                ; no peephole into a new word
        STR3    r0, r1, P_LITEND
        STR3    r0, r1, P_CMPEND
        STR3    r0, r1, P_POPEND
        RET
@noname:
        MOVI2   r0, -16
        B       A, throw_r0
@long:  MOVI2   r0, -19
        B       A, throw_r0
        HEAD    w_colon, w_2store, ":", 1, 0, 0
        CALL    w_parsename
        CALL    w_header
        LDR3    r0, r30, G_LAST         ; hidden until ;
        LDR3    r1, r0, -4
        MOVI2   r2, F_HIDDEN
        OR2     r1, r2
        STR3    r1, r0, -4
        MOVI2   r0, -1
        STR3    r0, r31, U_STATE
        LDA     r0, LEAVES
        STR3    r0, r30, G_LSP
        MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        STR3    r0, r30, G_LABEL
        LDA     r1, UNCL_FWD            ; no IF, no BEGIN open
        STR     r0, r1
        STR3    r0, r1, 4
        RET
        HEAD    w_semicolon, w_sfind, ";", 1, F_IC, 0
        LDA     r1, UNCL_FWD            ; all closed? the LEAVE stack too (DO .. NEXT,
        LDR     r0, r1                  ; a LEAVE outside a loop)
        CMPI2   r0, 0
        B       NE, @open
        LDR3    r0, r1, 4
        CMPI2   r0, 0
        B       NE, @open
        LDA     r1, LEAVES
        LDR3    r0, r30, G_LSP
        CMP2    r0, r1
        B       EQ, @closed
@open:  MOVI2   r0, -22
        B       A, throw_r0
@closed:
        CALL    c_tail                  ; the last thing a call (and no branch to
        CMPI2   r5, 0                   ; the end)? then a jump instead
        B       NE, @end
        CALL    c_short                 ; a short word: its callers get a copy of it
        MOVI2   r4, $01                 ; RET
        CALL    c_ins
@end:   LDR3    r0, r30, G_LAST         ; it can be found now
        LDR3    r1, r0, -4
        MOVI2   r2, -(F_HIDDEN + 1)
        AND2    r1, r2
        STR3    r1, r0, -4
        MOVI2   r0, 0
        STR3    r0, r31, U_STATE
        STR3    r0, r30, G_CALLAT
        LDA     r1, PEEP
        STR3    r0, r1, P_LITEND
        STR3    r0, r1, P_CMPEND
        STR3    r0, r1, P_POPEND
        RET
; :NONAME ( -- xt ): a definition without a name, ended by ; as :'s. Its code starts
; at a 16-byte line with a header cell of 0 in front (no name, no link, INL 0: it is
; called), which COMPILE, and ; read as any word's. It is in no word list.
        HEAD    w_noname, w_doterror, ":NONAME", 7, 0, 0
        LDR3    r2, r31, U_DP
        MOV2    r3, r2                  ; the padding: -(HERE + 4) & 15
        ADDI2   r3, 4
        MOVI2   r4, 0
        SUB3    r3, r4, r3
        MOVI2   r4, 15
        AND2    r3, r4
        MOVI2   r4, 0
@pad:   CMPI2   r3, 0
        B       EQ, @cell
        STRB    r4, r2
        INCR    r2
        DECR    r3
        B       A, @pad
@cell:  STR     r4, r2                  ; the header cell: 0
        INCWR   r2                      ; the xt
        STR3    r2, r30, G_LAST         ; for ; and RECURSE
        STR3    r2, r31, U_DP
        DUP
        MOVR    T, r2
        MOVI2   r0, -1
        STR3    r0, r31, U_STATE
        LDA     r0, LEAVES
        STR3    r0, r30, G_LSP
        MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        STR3    r0, r30, G_LABEL
        LDA     r1, UNCL_FWD            ; no IF, no BEGIN open
        STR     r0, r1
        STR3    r0, r1, 4
        LDA     r1, PEEP
        STR3    r0, r1, P_LITEND
        STR3    r0, r1, P_CMPEND
        STR3    r0, r1, P_POPEND
        RET
        HEAD    w_immediate, w_semicolon, "IMMEDIATE", 9, 0, 0
        LDR3    r0, r30, G_LAST
        LDR3    r1, r0, -4
        MOVI2   r2, F_IMMEDIATE
        OR2     r1, r2
        STR3    r1, r0, -4
        RET
        HEAD    w_create, w_find, "CREATE", 6, 0, 0
        CALL    w_parsename
        CALL    w_header
        LDR3    r0, r30, G_LAST
        LDR3    r1, r0, -4
        MOVI2   r2, F_CREATED
        OR2     r1, r2
        STR3    r1, r0, -4
        MOV2    r3, r0                  ; its code: DUP LIT24 body RET
        ADDI2   r3, BODY
        MOVI2   r4, $02
        STRB    r4, r0
        MOVI2   r4, -64                 ; $C0
        STRB3   r4, r0, 1
        STRB3   r3, r0, 2
        MOVI2   r2, 8
        LSR3    r4, r3, r2
        STRB3   r4, r0, 3
        MOVI2   r2, 16
        LSR3    r4, r3, r2
        STRB3   r4, r0, 4
        MOVI2   r4, $01
        STRB3   r4, r0, 5
        STR3    r3, r31, U_DP           ; HERE: the body
        RET
        HEAD    w_variable, w_dots, "VARIABLE", 8, 0, 0
        CALL    w_create
        LDR3    r0, r30, G_LAST         ; inlined: its DUP LIT24 (5 bytes)
        LDR3    r1, r0, -4
        MOVI2   r2, 5
        MOVI2   r3, H_INL_SHIFT
        LSL2    r2, r3
        OR2     r1, r2
        STR3    r1, r0, -4
        LDR3    r0, r31, U_DP           ; one cell, 0
        MOVI2   r1, 0
        STR     r1, r0
        INCWR   r0
        STR3    r0, r31, U_DP
        RET
        HEAD    w_constant, w_word, "CONSTANT", 8, 0, 0
        CALL    w_parsename             ; ( x "name" -- )
        CALL    w_header
        LDR3    r0, r30, G_LAST
        MOVR    r6, T
        DROP
        MOVI2   r4, $02                 ; DUP LIT24 x
        STRB    r4, r0
        MOVI2   r4, -64
        STRB3   r4, r0, 1
        STRB3   r6, r0, 2
        MOVI2   r2, 8
        LSR3    r4, r6, r2
        STRB3   r4, r0, 3
        MOVI2   r2, 16
        LSR3    r4, r6, r2
        STRB3   r4, r0, 4
        MOVI2   r2, 8
        LSL3    r7, r6, r2
        ASR2    r7, r2
        CMP2    r7, r6
        B       NE, @32
        MOVI2   r4, $01                 ; RET
        STRB3   r4, r0, 5
        MOVI2   r5, 5
        B       A, @inl
@32:    MOVI2   r4, $45                 ; LITH x >> 24, RET
        STRB3   r4, r0, 5
        MOVI2   r2, 24
        LSR3    r4, r6, r2
        STRB3   r4, r0, 6
        MOVI2   r4, $01
        STRB3   r4, r0, 7
        MOVI2   r5, 7
@inl:   LDR3    r1, r0, -4
        MOVI2   r2, H_INL_SHIFT
        LSL2    r5, r2
        OR2     r1, r5
        STR3    r1, r0, -4
        ADDI2   r0, 16
        STR3    r0, r31, U_DP
        RET
        HEAD    w_does, w_sharp, "DOES>", 5, F_IC, 0
        LDA     r6, w_pdoes             ; (DOES>), then the code of DOES>
        CALL    c_call
        CALL    c_label
        MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        RET
; (DOES>): the newest word (CREATEd) goes on with the code after the call: its
; line becomes DUP LIT24 body, JMPL code. Then back to the caller of the defining
; word. JMPL (24-bit offset, +-8 MB), not CBRL (20 bits, +-512 KB): a word CREATEd
; more than 512 KB above its DOES> code (VOCABULARY's, in wordlists.fs) jumped 1 MB off.
        HEAD    w_pdoes, w_dotparen, "(DOES>)", 7, 0, 0
        LDR3    r0, r30, G_LAST
        MOV2    r6, R                   ; the code after DOES>
        MOVI2   r4, -61                 ; $C3 JMPL at xt + 5
        STRB3   r4, r0, 5
        SUB3    r9, r6, r0
        ADDI2   r9, -9                  ; from the next instruction, xt + 9
        STRB3   r9, r0, 6               ; the offset, the lowest byte first
        MOVI2   r2, 8
        ASR3    r4, r9, r2
        STRB3   r4, r0, 7
        MOVI2   r2, 16
        ASR3    r4, r9, r2
        STRB3   r4, r0, 8
        LDR3    R, RSP, 4               ; R dropped: back past the defining word
        ADDI2   RSP, 4
        RET

; ---------------------------------------------------------------- compiling
        HEAD    w_lbracket, w_immediate, "[", 1, F_IMMEDIATE, 0
        MOVI2   r0, 0
        STR3    r0, r31, U_STATE
        RET
        HEAD    w_rbracket, w_slashstar, "]", 1, 0, 0
        MOVI2   r0, -1
        STR3    r0, r31, U_STATE
        LDA     r1, PEEP                ; no peephole across [ ... ]
        MOVI2   r0, 0
        STR3    r0, r1, P_LITEND
        STR3    r0, r1, P_CMPEND
        STR3    r0, r1, P_POPEND
        RET
        HEAD    w_compilecomma, w_lbracket, "COMPILE,", 8, 0, 0
        MOVR    r6, T                   ; ( xt -- ): a call, or its code inlined
        DROP
        LDR3    r1, r6, -4
        MOVI2   r2, H_INL_SHIFT
        LSR2    r1, r2
        MOVI2   r2, 15
        AND3    r7, r1, r2
        B       EQ, @peep
        LDRB    r2, r6                  ; DUP and a LIT, nothing else (CONSTANT,
        CMPI2   r2, $02                 ; VARIABLE, TRUE, BL ...): its literal
        B       NE, @peep
        LDRSB3  r2, r6, 1
        LDRSB3  r3, r6, 2               ; r3: the value's low byte, signed
        CMPI2   r2, $40
        B       EQ, @l8
        CMPI2   r2, -128                ; $80 LIT16
        B       EQ, @l16
        CMPI2   r2, -64                 ; $C0 LIT24
        B       NE, @peep
        LDRB3   r3, r6, 2
        LDRB3   r4, r6, 3
        MOVI2   r2, 8
        LSL2    r4, r2
        OR2     r3, r4
        CMPI2   r7, 5
        B       EQ, @l24
        CMPI2   r7, 7                   ; LIT24 and LITH ($45)
        B       NE, @peep
        LDRB3   r2, r6, 5
        CMPI2   r2, $45
        B       NE, @peep
        LDRB3   r4, r6, 4
        MOVI2   r2, 16
        LSL2    r4, r2
        OR2     r3, r4
        LDRB3   r4, r6, 6
        MOVI2   r2, 24
        LSL2    r4, r2
        B       A, @val
@l24:   LDRSB3  r4, r6, 4
        MOVI2   r2, 16
        LSL2    r4, r2
        B       A, @val
@l16:   CMPI2   r7, 4
        B       NE, @peep
        LDRB3   r3, r6, 2
        LDRSB3  r4, r6, 3
        MOVI2   r2, 8
        LSL2    r4, r2
@val:   OR2     r3, r4
        B       A, @lit
@l8:    CMPI2   r7, 3                   ; DUP LIT8 n: r3 already
        B       NE, @peep
@lit:   MOV2    r6, r3
        B       A, c_lit
@peep:  CALL    c_pair                  ; one instruction with the word before?
        CMPI2   r5, 0
        B       NE, @ret
        CALL    c_peep                  ; the peephole: r5 = 0 not done, r6 kept
        CMPI2   r5, 0
        B       NE, @ret
        LDR3    r1, r6, -4
        MOVI2   r2, H_INL_SHIFT
        LSR2    r1, r2
        MOVI2   r2, 15
        AND3    r7, r1, r2
        B       EQ, c_call
        B       A, c_inl
@ret:   RET
        HEAD    w_literal, w_constant, "LITERAL", 7, F_IC, 0
        MOVR    r6, T
        DROP
        B       A, c_lit
        HEAD    w_recurse, w_source, "RECURSE", 7, F_IC, 0
        LDR3    r6, r30, G_LAST
        B       A, c_call
        HEAD    w_bracktick, w_rbracket, "[']", 3, F_IC, 0
        CALL    w_tick
        MOVR    r6, T
        DROP
        B       A, c_lit
        HEAD    w_brackchar, w_recurse, "[CHAR]", 6, F_IC, 0
        CALL    w_char
        MOVR    r6, T
        DROP
        B       A, c_lit
        HEAD    w_postpone, w_dot, "POSTPONE", 8, F_IC, 0
        CALL    w_parsename
        CALL    w_sfind
        CMPI2   T, 0
        B       EQ, undefined
        DROP                            ; ( xt h )
        MOVR    r0, T
        DROP
        MOVR    r6, T
        DROP
        MOVI2   r1, F_IMMEDIATE
        AND2    r0, r1
        B       NE, c_call              ; immediate: a call of it
        CALL    c_lit                   ; else: code that compiles it
        LDA     r6, w_compilecomma
        B       A, c_call
        HEAD    w_exit, w_postpone, "EXIT", 4, F_IC, 0
        CALL    c_tail                  ; after a call: a jump (a tail call)
        CMPI2   r5, 0
        B       NE, @done
        MOVI2   r4, $01                 ; RET
        CALL    c_ins
@done:  MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        RET

; ---------------------------------------------------------------- control
        HEAD    w_if, w_paren, "IF", 2, F_IC, 0
        CALL    c_fopen
        CALL    c_cond                  ; ( -- orig ): r8 the branch's condition
        CALL    c_fwd
        DUP
        MOVR    T, r10
        RET
        HEAD    w_else, w_create, "ELSE", 4, F_IC, 0
        CALL    c_fhas
        MOVI2   r8, $E                  ; ( orig -- orig' )
        CALL    c_fwd
        MOV2    r12, r10
        MOVR    r10, T
        LDR3    r6, r31, U_DP
        CALL    c_resolve
        CALL    c_label
        MOVR    T, r12
        RET
        HEAD    w_then, w_noname, "THEN", 4, F_IC, 0
        CALL    c_fclose
        MOVR    r10, T                  ; ( orig -- )
        DROP
        LDR3    r6, r31, U_DP
        CALL    c_resolve
        B       A, c_label
        HEAD    w_begin, w_colon, "BEGIN", 5, F_IC, 0
        CALL    c_bopen
        CALL    c_label                 ; ( -- dest )
        DUP
        MOVR    T, r0
        RET
        HEAD    w_until, w_then, "UNTIL", 5, F_IC, 0
        CALL    c_bclose
        CALL    c_cond                  ; ( dest -- ): r8 the branch's condition
        MOVR    r6, T
        DROP
        B       A, c_cbrl
        HEAD    w_again, w_number, "AGAIN", 5, F_IC, 0
        CALL    c_bclose
        MOVR    r6, T                   ; ( dest -- )
        DROP
        MOVI2   r8, $E
        B       A, c_cbrl
        HEAD    w_while, w_lessnum, "WHILE", 5, F_IC, 0
        CALL    w_if                    ; ( dest -- orig dest )
        SWAP
        RET
        HEAD    w_repeat, w_spaces, "REPEAT", 6, F_IC, 0
        CALL    w_again                 ; ( orig dest -- )
        B       A, w_then
        HEAD    w_do, w_begin, "DO", 2, F_IC, 0
        CALL    c_bopen
        LDA     r6, t_do                ; ( -- dest )
        LDA     r7, t_do_end - t_do
do_common:
        CALL    c_copy
        MOVI2   r10, 0                  ; the LEAVE stack: where this loop's begin
        CALL    c_lpush
        CALL    c_label
        DUP
        MOVR    T, r0
        RET
        HEAD    w_qdo, w_if, "?DO", 3, F_IC, 0
        CALL    c_bopen
        LDA     r6, t_qdo
        LDA     r7, t_qdo_end - t_qdo
        CALL    c_copy
        MOVI2   r10, 0
        CALL    c_lpush
        MOVI2   r8, 0                   ; EQ: the loop is skipped
        CALL    c_fwd
        CALL    c_lpush
        CALL    c_label
        DUP
        MOVR    T, r0
        RET
        HEAD    w_leave, w_pkey, "LEAVE", 5, F_IC, 0
        MOVI2   r8, $E
        CALL    c_fwd
        B       A, c_lpush
        HEAD    w_loop, w_header, "LOOP", 4, F_IC, 0
        CALL    c_dclose
        LDA     r6, t_loop              ; ( dest -- )
        LDA     r7, t_loop_end - t_loop
        CALL    c_copy
        MOVR    r6, T
        DROP
        MOVI2   r8, 1                   ; NE: not at the limit
loop_common:
        CALL    c_cbrl
        CALL    c_leaves
        LDA     r6, w_unloop
        MOVI2   r7, 7
        B       A, c_copy
        HEAD    w_ploop, w_loop, "+LOOP", 5, F_IC, 0
        CALL    c_dclose
        LDA     r6, t_ploop
        LDA     r7, t_ploop_end - t_ploop
        CALL    c_copy
        MOVR    r6, T
        DROP
        MOVI2   r8, 5                   ; PL: the sign did not change
        B       A, loop_common
        HEAD    w_unloop, w_cold, "UNLOOP", 6, F_COMPILE, 7
        LDR3    R, RSP, 8
        ADDI2   RSP, 8
        RET
        HEAD    w_i, w_uless, "I", 1, F_COMPILE, 3
        DUP
        MOVR    T, R
        RET
        HEAD    w_j, w_do, "J", 1, F_COMPILE, 5
        DUP
        LDR3    T, RSP, 8
        RET
        HEAD    w_for, w_bracktick, "FOR", 3, F_IC, 0
        CALL    c_bopen
        LDA     r6, w_tor               ; ( -- dest ): PUSH DROP
        MOVI2   r7, 2
        CALL    c_copy
        CALL    c_label
        DUP
        MOVR    T, r0
        RET
        HEAD    w_next, w_until, "NEXT", 4, F_IC, 0
        CALL    c_bclose
        MOVR    r6, T                   ; ( dest -- ): UNEXT in the line, or NEXT2 R
        DROP                            ; / NEXT3 R
        LDR3    r0, r31, U_DP
        XOR3    r2, r0, r6
        MOVI2   r3, -16
        AND2    r2, r3
        B       NE, @far
        MOVI2   r2, 15                  ; in this line: UNEXT, if it fits there
        AND3    r4, r6, r2
        MOVI2   r2, 8
        LSL2    r4, r2
        MOVI2   r2, $48
        OR2     r4, r2
        CALL    c_fit
        CMPI2   r1, 0
        B       NE, c_ins
@far:   MOVI2   r1, 3
        CALL    c_room
        SUB3    r9, r6, r0
        ADDI2   r9, -3
        MOVI2   r3, -120                ; $88 NEXT2
        MOVI2   r2, 24
        LSL3    r7, r9, r2
        ASR2    r7, r2
        CMP2    r7, r9
        B       EQ, @n
        MOVI2   r1, 4
        CALL    c_room
        SUB3    r9, r6, r0
        ADDI2   r9, -4
        MOVI2   r3, -56                 ; $C8 NEXT3
@n:     MOVI2   r2, 8
        LSL3    r4, r9, r2
        MOVI2   r2, $22                 ; R
        OR2     r4, r2
        B       A, c_op

; ---------------------------------------------------------------- strings
; c_string ( a n -- ): a counted string at HERE (data in the code: no tail call)
c_string:
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        LDR3    r2, r31, U_DP
        STRB    r1, r2
        INCR    r2
@l:     CMPI2   r1, 0
        B       EQ, @e
        LDRB    r3, r0
        STRB    r3, r2
        INCR    r0
        INCR    r2
        DECR    r1
        B       A, @l
@e:     STR3    r2, r31, U_DP
        MOVI2   r0, 0
        STR3    r0, r30, G_CALLAT
        RET
        HEAD    w_squote, w_compilecomma, "S\"", 2, F_IMMEDIATE, 0
        PUSHL   '"'                     ; ( "ccc" -- a n )
        CALL    w_parse
        LDR3    r0, r31, U_STATE
        CMPI2   r0, 0
        B       EQ, @interp
        LDA     r6, w_psquote           ; compiling: (S") and the string
        CALL    c_call
        B       A, c_string
@interp:
        MOVR    r1, T                   ; interpreting: the string into SBUF, behind
        MOV2    r0, S                   ; the one before; no room there: at its start
        LDA     r4, SBUF_SIZE
        CMP2    r4, r1
        B       LO, @long
        LDA     r5, SBUF_AT
        LDR     r2, r5
        ADD3    r3, r2, r1
        CMP2    r4, r3
        B       LO, @start
        B       A, @at
@start: MOVI2   r2, 0
        MOV2    r3, r1
@at:    STR     r3, r5
        LDA     r4, SBUF
        ADD2    r2, r4
        MOV2    S, r2
@l:     CMPI2   r1, 0
        B       EQ, @r
        LDRB    r3, r0
        STRB    r3, r2
        INCR    r0
        INCR    r2
        DECR    r1
        B       A, @l
@r:     RET
@long:  PUSHL   -18                     ; too long
        B       A, w_throw
        HEAD    w_psquote, w_j, "(S\")", 4, 0, 0
        DUP                             ; ( -- a n ): the string after the call
        MOVR    T, R
        LDRB    r0, T
        INC
        DUP
        MOVR    T, r0
        ADD3    r1, S, T
        MOV2    R, r1                   ; back after it
        RET
        HEAD    w_dotquote, w_evaluate, ".\"", 2, F_IC, 0
        PUSHL   '"'
        CALL    w_parse
        LDA     r6, w_pdotquote
        CALL    c_call
        B       A, c_string
        HEAD    w_pdotquote, w_psquote, "(.\")", 4, 0, 0
        DUP
        MOVR    T, R
        LDRB    r0, T
        INC
        DUP
        MOVR    T, r0
        ADD3    r1, S, T
        MOV2    R, r1
        B       A, w_type
        HEAD    w_abortq, w_quit, "ABORT\"", 6, F_IC, 0
        PUSHL   '"'
        CALL    w_parse
        LDA     r6, w_pabortq
        CALL    c_call
        B       A, c_string
        HEAD    w_pabortq, w_search, "(ABORT\")", 8, 0, 0
        DUP                             ; ( f -- ): THROW -2 if f
        MOVR    T, R
        LDRB    r0, T
        ADD3    r1, T, r0
        INCR    r1
        MOV2    R, r1
        SWAP
        CMPI2   T, 0
        DROP
        B       NE, @abort
        DROP
        RET
@abort: STR3    T, r30, G_ABORTMSG
        MOVI2   T, -2
        B       A, w_throw

; ---------------------------------------------------------------- the SD card, blocks
; @chain COMPUTER
        HEAD    w_sdread, w_noblink, "SD-READ", 7, 0, 0
        MOVR    r9, T                   ; ( addr lba -- ior ): the card's block lba
        DROP                            ; (512 bytes) to addr; ior 0: done
        MOVR    r10, T
        CALL    brk_off                 ; no break in the middle of it
        CALL    sd_read
        MOVR    T, r0
        B       A, brk_on
        HEAD    w_sdwrite, w_twinat, "SD-WRITE", 8, 0, 0
        MOVR    r9, T                   ; ( addr lba -- ior ): 512 bytes from addr
        DROP                            ; to the card's block lba
        MOVR    r10, T
        CALL    brk_off
        CALL    sd_write
        MOVR    T, r0
        B       A, brk_on
        HEAD    w_crc32, 0, "CRC32", 5, 0, 0
        MOVR    r3, T                   ; ( a n -- u ): the CRC-32 of n bytes from a on
        DROP
        MOVR    r2, T
        CALL    crc32
        MOVR    T, r1
        RET
        HEAD    w_crc32on, w_guicode, "CRC32+", 6, 0, 0
        MOVR    r3, T                   ; ( u a n -- u' ): the CRC-32 u goes on over n
        DROP                            ; bytes from a on (u 0: the first ones)
        MOVR    r2, T
        DROP
        INV
        MOVR    r1, T
        CALL    crc32_on
        MOVR    T, r1
        RET
        HEAD    w_sdreads, w_blinkrate, "SD-READS", 8, 0, 0
        LDA     r6, sd_reads            ; ( addr lba n -- ior ): n of the card's blocks
sd_many:                                ; from lba on to addr, in one go
        MOVR    r18, T
        DROP
        MOVR    r9, T
        DROP
        MOVR    r10, T
sd_some:
        MOVI2   T, 0                    ; none at all: done
        CMPI2   r18, 0
        B       EQ, @r
        CALL    brk_off
        DUP                             ; the routine r6
        MOVR    T, r6
        CALL    w_execute
        MOVR    T, r0
        B       A, brk_on
@r:     RET
        HEAD    w_sdwrites, w_clockrtc, "SD-WRITES", 9, 0, 0
        LDA     r6, sd_writes           ; ( addr lba n -- ior ): n blocks from addr to
        B       A, sd_many              ; the card's from lba on, in one go
        HEAD    w_sderase, w_sdwrite, "SD-ERASE", 8, 0, 0
        LDA     r6, sd_erase            ; ( lba n -- ior ): the card's n blocks from lba
        MOVR    r18, T                  ; on hold nothing any more
        DROP
        MOVR    r9, T
        B       A, sd_some
; @chain FORTH
        HEAD    w_block, w_dotquote, "BLOCK", 5, 0, 0
        MOVR    r0, T                   ; ( u -- addr ): block u in a buffer, read
        MOVI2   r20, 1
block_common:
        CALL    brk_off
        CALL    block_get
        CALL    brk_on
        CMPI2   r0, 0
        B       NE, throw_r0
        MOVR    T, r14
        RET
        HEAD    w_buffer, w_abort, "BUFFER", 6, 0, 0
        MOVR    r0, T                   ; ( u -- addr ): a buffer for block u, not read
        MOVI2   r20, 0
        B       A, block_common
        HEAD    w_update, w_ploop, "UPDATE", 6, 0, 0
        LDR3    r16, r30, G_BCUR        ; the last BLOCK / BUFFER was changed
        CALL    buf_ptrs
        MOVI2   r1, 1
        STR3    r1, r15, 4
        RET
        HEAD    w_savebufs, w_block, "SAVE-BUFFERS", 12, 0, 0
        MOVI2   r21, 0                  ; the changed buffers onto the card
@l:     MOV2    r16, r21
        CALL    brk_off
        CALL    buf_save
        CALL    brk_on
        CMPI2   r0, 0
        B       NE, @err
        INCR    r21
        CMPI2   r21, NBUF
        B       LO, @l
        RET
@err:   MOVI2   r0, -34
        B       A, throw_r0
        HEAD    w_emptybufs, w_udot, "EMPTY-BUFFERS", 13, 0, 0
        B       A, empty_bufs           ; forgotten, changed or not
        HEAD    w_flush, w_i, "FLUSH", 5, 0, 0
        CALL    w_savebufs
        B       A, empty_bufs
        GLOBV   w_blk, w_throw, "BLK", 3, G_BLK
        GLOBV   w_scr, w_sleep, "SCR", 3, G_SCR
        GLOBV   w_received, w_brackchar, "RECEIVED", 8, G_RECVLEN
        HEAD    w_damaged, w_unloop, "DAMAGED?", 8, 0, 0
        DUP                             ; ( -- f ): the block of the last BLOCK did
        LDR3    r16, r30, G_BCUR        ; not match its CRC when it was read (a
        CALL    buf_ptrs                ; source block, a directory block)
        LDR3    T, r15, 4
        MOVI2   r1, 2
        AND2    T, r1
        SET     TZ
        INV
        RET
; src_note: from HERE on block r2 is compiled (0: none, a line typed): an entry (HERE, r2)
; into the log SRC-LOG (editor.fs), for SOURCE-OF. LOAD calls it when it begins with a
; block and when it is back in the one before. An entry with the same HERE is replaced;
; the log full: the words from here on have no block. Uses r0 .. r4.
src_note:
        LDA     r1, SRC_LOG_P
        LDR     r1, r1                  ; the log: the last entry, its end, the entries
        CMPI2   r1, 0
        B       EQ, @no
        LDR     r3, r1
        LDR3    r0, r31, U_DP
        LDR     r4, r3
        CMP2    r4, r0
        B       EQ, @same
        ADDI2   r3, 8
        LDR3    r4, r1, 4
        CMP2    r3, r4
        B       EQ, @full
        STR     r3, r1
        STR     r0, r3
@same:  STR3    r2, r3, 4
@no:    RET
@full:  MOVI2   r2, 0
        STR3    r2, r3, -4
        RET
        HEAD    w_load, w_again, "LOAD", 4, 0, 0
        LDR3    r0, r30, G_BLK          ; ( u -- ): interpret block u
        DUP
        MOVR    T, r0
        PUSH                            ; BLK kept on the return stack
        DROP
@blk:   STR3    T, r30, G_BLK           ; ( u -- ): interpret source block u
        CALL    w_block
        CALL    src_check               ; a source block: its text
        LDRB3   r0, T, SRC_FORMAT       ; FORTH text, not Scheme's (-278)
        CMPI2   r0, SRC_SCHEME
        B       EQ, @scm
        LDR3    r16, r30, G_BCUR        ; its buffer pinned while the text is read:
        CALL    pin_ptr                 ; no other block takes it (a LOAD in it,
        LDR     r2, r1                  ; BLOCK, the GUI's directories)
        INCR    r2
        STR     r2, r1
        DUP
        MOVR    T, r16
        PUSH                            ; the buffer kept on the return stack
        DROP
        LDR3    r2, r30, G_BLK          ; its words begin at HERE
        CALL    src_note
        LDA     r1, LERR_BLK            ; no error yet
        MOVI2   r0, 0
        STR     r0, r1
        ADDI2   T, SRC_HEAD
        PUSHL   SRC_COLS * SRC_ROWS
        PUSHL   w_evaluate              ; caught: an error unpins it too
        CALL    w_catch                 ; ( text n -- 0 | text n code )
        DUP                             ; POP writes T: the result kept under it
        POP                             ; ( .. code buf ): its pin away
        MOVR    r16, T
        DROP
        CALL    pin_ptr
        LDR     r2, r1
        DECR    r2
        STR     r2, r1
        CMPI2   T, 0
        B       NE, @thr
        DROP
        PUSHL   0                       ; then the block it CHAINs to (its buffer
        LDR3    T, r30, G_BLK           ; may hold another block by now)
        CMPI2   T, 0                    ; BLK 0: \\S ended the chain
        B       EQ, @end
        CALL    w_block
        LDR3    T, T, SRC_NEXT
        CMPI2   T, 0
        B       NE, @blk
@end:   POP
        STR3    T, r30, G_BLK
        MOVR    r2, T                   ; on in the block with the LOAD (0: none)
        DROP
        B       A, src_note
@scm:   LDA     r0, -278                ; a Scheme block: (load u) in Scheme
        B       A, throw_r0
@thr:   MOVR    r0, T                   ; an error in the text: BLK as before the
        DROP                            ; LOAD, then THROW it on
        DROP
        LDA     r1, LERR_BLK            ; where it was, for LOAD-ERROR: a LOAD in the
        LDR     r2, r1                  ; text has written it already, or this block
        CMPI2   r2, 0                   ; and >IN, as EVALUATE has left it
        B       NE, @old
        LDA     r2, LERR_EIN
        LDR     r2, r2
        LDR3    r3, r30, G_BLK
        STR     r3, r1
        STR3    r2, r1, 4
@old:
        POP                             ; text: the old BLK in its place
        STR3    T, r30, G_BLK
        MOVR    r2, T
        DROP
        MOV2    r10, r0                 ; (the code)
        CALL    src_note
        MOV2    r0, r10
        B       A, throw_r0
        HEAD    w_thru, w_cmove, "THRU", 4, 0, 0
@l:     CMP                             ; ( u1 u2 -- ): LOAD u1 .. u2
        B       GT, @done
        OVER
        CALL    w_load
        SWAP
        INC
        SWAP
        B       A, @l
@done:  DROP
        DROP
        RET
; \S ?\S \\S ?\\S: a block ends its own LOAD. \S skips the rest of the source (>IN =
; #SOURCE); LOAD then goes on with the block it CHAINs to. \\S also sets BLK to 0, so
; LOAD follows no CHAIN; an outer LOAD or THRU goes on. At the prompt: the rest of the line.
        HEAD    w_bslashs, w_qdo, "\\S", 2, 0, 0
        LDR3    r0, r31, U_NSOURCE      ; ( -- ): the rest of the source skipped
        STR3    r0, r31, U_IN
        RET
        HEAD    w_qbslashs, w_pdotquote, "?\\S", 3, 0, 0
        CMPI2   T, 0                    ; ( f -- ): \S if f is true
        DROP
        B       NE, w_bslashs
        RET
        HEAD    w_bslash2s, w_savebufs, "\\\\S", 3, 0, 0
        MOVI2   r0, 0                   ; ( -- ): \S, and no CHAIN after this block
        STR3    r0, r30, G_BLK
        B       A, w_bslashs
        HEAD    w_qbslash2s, w_leave, "?\\\\S", 4, 0, 0
        CMPI2   T, 0                    ; ( f -- ): \\S if f is true
        DROP
        B       NE, w_bslash2s
        RET
        HEAD    w_list, w_dzequal, "LIST", 4, 0, 0
        STR3    T, r30, G_SCR           ; ( u -- ): source block u, 56 lines of 72
        CALL    w_block
        CALL    src_check
        PUSHL   '['                     ; [u] the title, next, shadow, version
        CALL    w_emit
        LDR3    r0, r30, G_SCR
        DUP
        MOVR    T, r0
        CALL    udot0
        ZDOTQ   "] "
        DUP
        ADDI2   T, SRC_TITLE
        PUSHL   SRC_TLEN
        CALL    type_clean
        DUP
        LDR3    T, T, SRC_NEXT
        CMPI2   T, 0
        B       EQ, @nn
        ZDOTQ   " next "
        CALL    udot0
        B       A, @sh
@nn:    DROP
@sh:    DUP
        LDR3    T, T, SRC_SHADOW
        CMPI2   T, 0
        B       EQ, @ns
        ZDOTQ   " shadow "
        CALL    udot0
        B       A, @ve
@ns:    DROP
@ve:    ZDOTQ   " version "
        DUP
        LDR3    T, T, SRC_VERSION
        CALL    udot0
        LDRB3   r0, T, SRC_FORMAT       ; Scheme text: said so
        CMPI2   r0, SRC_SCHEME
        B       NE, @fo
        ZDOTQ   " scheme"
@fo:    ADDI2   T, SRC_HEAD
        PUSHL   0                       ; ( text line )
@line:  CALL    w_cr
        DUP
        PUSHL   2
        CALL    w_udotr
        CALL    w_space
        OVER
        OVER
        MOVR    r0, T                   ; line * 72
        MOVI2   r1, 6
        LSL3    r2, r0, r1
        MOVI2   r1, 3
        LSL3    r3, r0, r1
        ADD3    T, r2, r3
        ADD                             ; ( text line a )
        PUSHL   SRC_COLS - 1
        PUSH
        DROP
@c:     DUP
        LDRB    T, T
        CMPI2   T, ' '
        B       HS, @p
        MOVI2   T, ' '                  ; control codes (and 0) as spaces
@p:     CALL    w_emit
        INC
        DECR    R
        B       PL, @c
        DUP
        POP
        DROP
        DROP
        INC
        CMPI2   T, SRC_ROWS
        B       LT, @line
        DROP
        DROP
        B       A, w_cr
; src_check ( addr -- addr ): the block at addr (the last BLOCK) a source block
; (SRC_MAGIC), else THROW -259; and not damaged (its CRC), else THROW -261
src_check:
        LDR     r0, T
        LDA     r1, SRC_MAGIC
        CMP2    r0, r1
        B       NE, @bad
        LDR3    r16, r30, G_BCUR        ; its buffer (the last BLOCK): damaged?
        CALL    buf_ptrs
        LDR3    r0, r15, 4
        MOVI2   r1, 2
        AND2    r0, r1
        B       NE, @dmg
        RET
@bad:   LDA     r0, -259
        B       A, throw_r0
@dmg:   LDA     r0, -261
        B       A, throw_r0
        HEAD    w_newsource, w_exit, "NEW-SOURCE", 10, 0, 0
        STR3    T, r30, G_SCR           ; ( u -- ): block u a new source block: the
        CALL    w_buffer                ; magic, the header 0, the text blank; changed
        MOVR    r0, T
        DROP
        LDA     r1, SRC_MAGIC
        STR     r1, r0
        INCWR   r0
        MOVI2   r1, 0
        MOVI2   r2, (SRC_HEAD - 4) / 4 - 1
@z:     STR     r1, r0
        INCWR   r0
        NEXT    r2, @z
        LDA     r1, $20202020
        LDA     r2, SRC_COLS * SRC_ROWS / 4 - 1
@s:     STR     r1, r0
        INCWR   r0
        NEXT    r2, @s
        B       A, w_update
        HEAD    w_line, w_qbslashs, "LINE", 4, 0, 0
        DUP                             ; ( n -- addr ): line n (0 .. 55) of the
        LDR3    T, r30, G_SCR           ; source block SCR (LIST, NEW-SOURCE set it)
        CALL    w_block
        SWAP
        MOVR    r0, T                   ; n * 72
        MOVI2   r1, 6
        LSL3    r2, r0, r1
        MOVI2   r1, 3
        LSL3    r3, r0, r1
        ADD3    T, r2, r3
        ADD
        ADDI2   T, SRC_HEAD
        RET
; @chain COMPUTER
        HEAD    w_sdinit, w_sdreads, "SD-INIT", 7, 0, 0
        MOVI2   r0, -1                  ; ( -- ior ): start the card (again)
        STR3    r0, r30, G_SDHC
        CALL    sd_start
        DUP
        MOVR    T, r0
        RET
        HEAD    w_sdblocks, w_sdwrites, "SD-BLOCKS", 9, 0, 0
        LDR3    r0, r30, G_SDBLKS       ; ( -- u ): the card's blocks of 512 bytes
        CMPI2   r0, 0                   ; (0: no card)
        B       NE, @r
        CALL    sd_start
        LDR3    r0, r30, G_SDBLKS
@r:     DUP
        MOVR    T, r0
        RET
; @chain FORTH
        HEAD    w_blocks, w_for, "BLOCKS", 6, 0, 0
        CALL    w_sdblocks              ; ( -- u ): FORTH's blocks on the card
        LSRI    BLK_SHIFT
        RET
; @chain COMPUTER
        HEAD    w_sdcsd, w_colours, "SD-CSD", 6, 0, 5
        DUP                             ; ( -- addr ): the card's CSD, 16 bytes
        LIT     SD_CSD
        RET
        HEAD    w_sdcid, w_sdcsd, "SD-CID", 6, 0, 5
        DUP                             ; ( -- addr ): its CID, 16 bytes
        LIT     SD_CID
        RET
        HEAD    w_sderrors, w_sdblocks, "SD-ERRORS", 9, 0, 5
        DUP                             ; ( -- addr ): how often a CRC was wrong, either way,
        LIT     SD_RD + RD_ERRS         ; since COLD (each time done again)
        RET
        HEAD    w_sdinfo, 0, "SD-INFO", 7, 0, 0
        CALL    w_sdblocks              ; ( -- ): what the card is
        CMPI2   T, 0
        B       EQ, @none
        LDR3    r0, r30, G_SDHC
        CMPI2   r0, 0
        B       EQ, @sc
        ZDOTQ   "SDHC/SDXC card, "
        B       A, @cap
@sc:    ZDOTQ   "SDSC card, "
@cap:   DUP
        LSRI    11
        CALL    w_udot
        ZDOTQ   "MB: "
        DUP
        CALL    w_udot
        ZDOTQ   "blocks of 512 bytes, "
        LSRI    BLK_SHIFT
        CALL    w_udot
        ZDOTQ   "FORTH blocks of 4 KB"
        CALL    w_cr
        ZDOTQ   "maker "                ; the CID
        PUSHL   SD_CID
        LDRB    T, T
        CALL    hex2
        ZDOTQ   ", OEM "
        PUSHL   SD_CID + 1
        PUSHL   2
        CALL    w_type
        ZDOTQ   ", product "
        PUSHL   SD_CID + 3
        PUSHL   5
        CALL    w_type
        ZDOTQ   ", revision "
        PUSHL   SD_CID + 8
        LDRB    T, T
        DUP
        LSRI    4
        CALL    digit_emit
        PUSHL   '.'
        CALL    w_emit
        MOVI2   r0, 15
        ANDR    T, r0
        CALL    digit_emit
        ZDOTQ   ", serial "
        LDA     r2, SD_CID + 9
        MOVI2   r0, 0
        MOVI2   r3, 3
@sn:    MOVI2   r1, 8
        LSL2    r0, r1
        LDRB    r1, r2
        OR2     r0, r1
        INCR    r2
        NEXT    r3, @sn
        DUP
        MOVR    T, r0
        CALL    hexdot
        ZDOTQ   ", made "
        LDA     r2, SD_CID              ; the year: 2000 + bits 19..12
        LDRB3   r0, r2, 13
        MOVI2   r1, 15
        AND2    r0, r1
        MOVI2   r1, 4
        LSL2    r0, r1
        LDRB3   r3, r2, 14
        LSR3    r4, r3, r1
        OR2     r0, r4
        LDA     r4, 2000
        ADD2    r0, r4
        DUP
        MOVR    T, r0
        PUSHL   0
        CALL    w_lessnum
        CALL    w_sharps
        CALL    w_numgreater
        CALL    w_type
        PUSHL   '-'
        CALL    w_emit
        PUSHL   SD_CID + 14             ; the month: bits 11..8, two digits
        LDRB    T, T
        MOVI2   r0, 15
        ANDR    T, r0
        PUSHL   10
        CALL    w_slashmod
        CALL    digit_emit
        CALL    digit_emit
        B       A, w_cr
@none:  DROP
        ZDOTQ   "no card"
        B       A, w_cr
; hex2 ( b -- ): two hex digits
hex2:   DUP
        LSRI    4
        MOVI2   r0, 15
        ANDR    T, r0
        CALL    digit_emit
        MOVI2   r0, 15
        ANDR    T, r0
; digit_emit ( n -- ): the digit 0 .. 35
digit_emit:
        CMPI2   T, 10
        B       LO, @d
        ADDI2   T, 7
@d:     ADDI2   T, '0'
        B       A, w_emit
        HEAD    w_font, w_sdread, "FONT", 4, 0, 0
        PUSHL   fonts_first             ; ( n f -- ): the card's font n (its 4 card
        CALL    w_catch                 ; blocks from 8 * FONTS + 4n) into font f of
        CMPI2   T, 0                    ; the font RAM; FONTS: the range, else
        DROP                            ; FONT_BLOCK
        B       EQ, @have
        PUSHL   FONT_BLOCK              ; (no volume, no FONTS: ( n f ) as it was)
@have:  MOVR    r22, T
        DROP
        MOVR    r18, T
        DROP
        MOVR    r17, T
        DROP
        MOVI2   r1, 2
        LSL3    r19, r17, r1
        MOVI2   r1, BLK_SHIFT
        LSL2    r22, r1
        ADD2    r19, r22
        MOVI2   r1, 7                   ; f: 0 .. 7
        AND2    r18, r1
        MOVI2   r1, 11
        LSL3    r20, r18, r1            ; 2048 f (fonts 0 .. 7 in one piece)
        LDA     r1, FONTRAM
        ADD2    r20, r1
        MOVI2   r21, 3
@l:     MOV2    r9, r19
        MOV2    r10, r20
        CALL    brk_off
        CALL    sd_read
        CALL    brk_on
        CMPI2   r0, 0
        B       NE, @err
        INCR    r19
        LDA     r1, 512
        ADD2    r20, r1
        NEXT    r21, @l
        RET
@err:   MOVI2   r0, -33
        B       A, throw_r0

; fonts_first ( -- u ): the range FONTS' first block
fonts_first:
        PUSHL   str_fonts
        PUSHL   5
        CALL    range_find
        CMPI2   T, 0
        B       EQ, no_range
        LDR3    T, T, 8
        RET
no_range:
        LDA     r0, -260
        B       A, throw_r0

; @chain FORTH
; ---------------------------------------------------------------- source blocks
        HEAD    w_title, w_received, "TITLE", 5, 0, 0
        DUP                             ; ( addr n -- ): the title of block SCR
        LDR3    T, r30, G_SCR           ; (32 characters at most)
        CALL    w_block
        CALL    src_check
        ADDI2   T, SRC_TITLE
        MOVR    r2, T
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        MOVI2   r3, SRC_TLEN
        MINU2   r1, r3
        MOVI2   r4, 0
@c:     MOVI2   r5, ' '
        CMP2    r4, r1
        B       HS, @pad
        ADD3    r5, r0, r4
        LDRB    r5, r5
@pad:   ADD3    r6, r2, r4
        STRB    r5, r6
        INCR    r4
        CMPI2   r4, SRC_TLEN
        B       LO, @c
        B       A, w_update
        HEAD    w_chain, w_qbslash2s, "CHAIN", 5, 0, 0
        DUP                             ; ( u -- ): LOAD of block SCR goes on with
        LDR3    T, r30, G_SCR           ; block u (0: no more)
        CALL    w_block
        CALL    src_check
        STR3    S, T, SRC_NEXT
        DROP
        DROP
        B       A, w_update
        HEAD    w_shadow, w_blk, "SHADOW", 6, 0, 0
        DUP                             ; ( u -- ): block u documents block SCR
        LDR3    T, r30, G_SCR           ; (0: none)
        CALL    w_block
        CALL    src_check
        STR3    S, T, SRC_SHADOW
        DROP
        DROP
        B       A, w_update
        HEAD    w_doc, w_udotr, "DOC", 3, 0, 0
        CALL    w_block                 ; ( u -- ): LIST block u's shadow block
        CALL    src_check
        LDR3    T, T, SRC_SHADOW
        CMPI2   T, 0
        B       NE, w_list
        LDA     r0, -264
        B       A, throw_r0
        HEAD    w_index, w_next, "INDEX", 5, 0, 0
@l:     CMP                             ; ( from to -- ): a line for each source
        B       GT, @done               ; block: its number, its title
        OVER
        CALL    w_block
        LDR     r0, T
        LDA     r1, SRC_MAGIC
        CMP2    r0, r1
        B       NE, @skip
        CALL    w_cr
        LDR3    r0, PSP, 4              ; ( from to blk ): from
        DUP
        MOVR    T, r0
        PUSHL   6
        CALL    w_udotr
        CALL    w_space
        ADDI2   T, SRC_TITLE
        PUSHL   SRC_TLEN
        CALL    type_clean
        B       A, @nx
@skip:  DROP
@nx:    SWAP
        INC
        SWAP
        B       A, @l
@done:  DROP
        DROP
        B       A, w_cr

; ---------------------------------------------------------------- the volume
; vol_block ( -- addr ): block 0, the volume block (else THROW -262)
vol_block:
        PUSHL   0
        CALL    w_block
        LDR     r0, T
        LDA     r1, VOL_MAGIC
        CMP2    r0, r1
        B       NE, @no
        RET
@no:    LDA     r0, -262
        B       A, throw_r0

; range_find ( a n -- entry | 0 ): the volume's range named a n (case does not
; matter, 8 characters at most)
range_find:
        CALL    vol_block
        MOVR    r2, T
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        ADDI2   r2, VOL_RANGES
        CMPI2   r1, 8
        B       HI, @none
@e:     LDRB    r3, r2
        CMPI2   r3, 0
        B       EQ, @none
        MOVI2   r4, 0
@c:     MOVI2   r5, ' '
        CMP2    r4, r1
        B       HS, @cmp
        ADD3    r5, r0, r4
        LDRB    r5, r5
        CMPI2   r5, 'a'
        B       LO, @cmp
        CMPI2   r5, 'z'
        B       HI, @cmp
        ADDI2   r5, -32
@cmp:   ADD3    r6, r2, r4
        LDRB    r6, r6
        CMP2    r5, r6
        B       NE, @next
        INCR    r4
        CMPI2   r4, 8
        B       LO, @c
        MOVR    T, r2                   ; found
        RET
@next:  ADDI2   r2, VOL_ENTRY
        B       A, @e
@none:  MOVI2   T, 0
        RET

        HEAD    w_newvolume, w_newsource, "NEW-VOLUME", 10, 0, 0
        CALL    w_blocks                ; ( addr n -- ): block 0 a new volume block,
        PUSHL   0                       ; named addr n, with the ranges BOOT, FONTS,
        CALL    w_buffer                ; SYSTEM, SOURCE, DIR, DATA; no startup block
        MOVR    r8, T                   ; ( addr n blocks vol )
        DROP
        MOVR    r7, T
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        MOV2    r2, r8                  ; all 0
        MOVI2   r3, 0
        LDA     r4, BLK_SIZE / 4 - 1
@z:     STR     r3, r2
        INCWR   r2
        NEXT    r4, @z
        LDA     r2, VOL_MAGIC
        STR     r2, r8
        MOVI2   r2, 2
        STR3    r2, r8, VOL_VERSION
        MOVI2   r3, 32                  ; the name
        MINU2   r1, r3
        MOV2    r2, r8
        ADDI2   r2, VOL_NAME
@n:     CMPI2   r1, 0
        B       EQ, @rg
        LDRB    r3, r0
        STRB    r3, r2
        INCR    r0
        INCR    r2
        DECR    r1
        B       A, @n
@rg:    LDA     r2, vol_default         ; the ranges
        MOV2    r3, r8
        ADDI2   r3, VOL_RANGES
        MOVI2   r4, VOL_DEFAULTS * VOL_ENTRY / 4 - 1
@r:     LDR     r5, r2
        STR     r5, r3
        INCWR   r2
        INCWR   r3
        NEXT    r4, @r
        LDA     r2, 65536               ; where DIR starts: 1048576 (4 GB) on a card
        LDA     r3, 2097152             ; of 8 GB or more, SOURCE then 1024 .. 1048575
        CMP2    r7, r3                  ; (1047552 blocks); a smaller card keeps
        B       LO, @small              ; SOURCE 1024 .. 65535
        LDA     r2, 1048576
@small: MOV2    r5, r2
        LDA     r4, 1024
        SUB2    r5, r4
        LDA     r3, VOL_RANGES + (VOL_DEFAULTS - 3) * VOL_ENTRY + 12
        ADD2    r3, r8
        STR     r5, r3                  ; SOURCE's size: up to DIR
        SUB2    r7, r2                  ; DIR and DATA: the rest of the card
        B       PL, @d
        MOVI2   r7, 0
@d:     MOV2    r6, r7                  ; DIR: 1/16 of it (6.25 %), in whole 4 MB
        MOVI2   r1, 4                   ; (1024 blocks, the erase unit)
        LSR2    r6, r1
        LDA     r1, 1023
        ADD2    r6, r1
        LDA     r1, -1024
        AND2    r6, r1
        MINU2   r6, r7                  ; (not more than there is)
        LDA     r3, VOL_RANGES + (VOL_DEFAULTS - 2) * VOL_ENTRY + 8
        ADD2    r3, r8
        STR     r2, r3                  ; DIR's first block
        STR3    r6, r3, 4               ; how many
        ADD2    r2, r6
        SUB2    r7, r6
        STR3    r2, r3, VOL_ENTRY       ; DATA's first block: after DIR
        STR3    r7, r3, VOL_ENTRY + 4   ; how many: the rest
        CALL    w_update
        B       A, w_savebufs
        HEAD    w_volume, w_while, "VOLUME", 6, 0, 0
        CALL    vol_block               ; ( -- ): the volume: its name, the startup
        ZDOTQ   "volume "               ; block, the ranges
        DUP
        ADDI2   T, VOL_NAME
        PUSHL   32
        CALL    type_clean
        ZDOTQ   " startup "
        DUP
        LDR3    T, T, VOL_STARTUP
        CALL    udot0
        ADDI2   T, VOL_RANGES
@l:     DUP
        LDRB    T, T
        CMPI2   T, 0
        DROP
        B       EQ, @end
        CALL    w_cr
        ZDOTQ   "  "
        DUP
        PUSHL   8
        CALL    type_clean
        DUP
        LDR3    T, T, 8
        PUSHL   11
        CALL    w_udotr
        DUP
        LDR3    T, T, 12
        PUSHL   11
        CALL    w_udotr
        ADDI2   T, VOL_ENTRY
        B       A, @l
@end:   DROP
        B       A, w_cr
        HEAD    w_range, w_tobody, "RANGE", 5, 0, 0
        CALL    w_parsename             ; ( "name" -- u n ): the range's first block
        CALL    range_find              ; and how many
        CMPI2   T, 0
        B       EQ, no_range
        DUP
        LDR3    T, T, 8
        SWAP
        LDR3    T, T, 12
        RET
        HEAD    w_setrange, w_volume, "SET-RANGE", 9, 0, 0
        CALL    w_parsename             ; ( u n "name" -- ): the range, new or changed
        OVER                            ; ( u n a len )
        OVER
        CALL    range_find
        CMPI2   T, 0
        B       NE, @have
        DROP                            ; new: after the last one
        CALL    vol_block
        ADDI2   T, VOL_RANGES
@end:   DUP
        LDRB    T, T
        CMPI2   T, 0
        DROP
        B       EQ, @have
        ADDI2   T, VOL_ENTRY
        B       A, @end
@have:  MOVR    r4, T                   ; ( u n a len entry )
        DROP
        MOVR    r1, T
        DROP
        MOVR    r0, T
        DROP
        MOVR    r3, T
        DROP
        MOVR    r2, T
        DROP
        MOVI2   r5, 8
        MINU2   r1, r5
        MOVI2   r5, 0                   ; the name: capitals, spaces after
@c:     MOVI2   r6, ' '
        CMP2    r5, r1
        B       HS, @st
        ADD3    r6, r0, r5
        LDRB    r6, r6
        CMPI2   r6, 'a'
        B       LO, @st
        CMPI2   r6, 'z'
        B       HI, @st
        ADDI2   r6, -32
@st:    ADD3    r7, r4, r5
        STRB    r6, r7
        INCR    r5
        CMPI2   r5, 8
        B       LO, @c
        STR3    r2, r4, 8
        STR3    r3, r4, 12
        CALL    w_update
        B       A, w_savebufs
        HEAD    w_startup, w_doc, "STARTUP", 7, 0, 0
        CALL    vol_block               ; ( u -- ): COLD loads block u (0: none)
        STR3    S, T, VOL_STARTUP
        DROP
        DROP
        CALL    w_update
        B       A, w_savebufs

; ---------------------------------------------------------------- images
; recv_image ( -- addr n ): an image from the serial port (as the boot loader takes
; it: the header of 32 bytes, then the payload), at HERE + 64 on, n bytes with the
; header; checked (THROW -263 if it is not a good one)
recv_image:
        ZDOTQ   "send the image"
        CALL    w_cr
        LDR3    r0, r31, U_DP
        ADDI2   r0, 64
        MOVI2   r1, -16
        AND2    r0, r1
        DUP
        MOVR    T, r0                   ; ( a )
        DUP
        PUSHL   32
        CALL    recv_bytes
        MOV2    r0, T                   ; the header
        LDR     r1, r0
        LDA     r2, $3233706D           ; "mp32"
        CMP2    r1, r2
        B       NE, bad_image
        MOVI2   r1, 0                   ; its words add up to 0
        MOVI2   r3, 7
@h:     LDR     r2, r0
        ADD2    r1, r2
        INCWR   r0
        NEXT    r3, @h
        CMPI2   r1, 0
        B       NE, bad_image
        LDR3    r1, T, 8                ; the size: not 0, a multiple of 4, room
        CMPI2   r1, 0
        B       EQ, bad_image
        MOVI2   r2, 3
        AND3    r2, r1, r2
        B       NE, bad_image
        CALL    w_unused
        LDR3    r1, S, 8
        LDA     r2, 1024
        ADD2    r1, r2
        CMP2    r1, T
        DROP
        B       HS, bad_image
        DUP                             ; ( a ): the payload
        LDR3    T, T, 8
        OVER
        ADDI2   T, 32
        OVER                            ; ( a size a+32 size )
        CALL    recv_bytes
        MOVR    r0, T                   ; ( a size ): its sum
        MOV2    r4, S
        ADDI2   r4, 32
        MOVI2   r1, 0
        MOVI2   r2, 2
        LSR3    r3, r0, r2
@p:     LDR     r2, r4
        ADD2    r1, r2
        INCWR   r4
        DECR    r3
        B       NE, @p
        LDR3    r2, S, 16
        CMP2    r1, r2
        B       NE, bad_image
        ZDOTQ   "received "
        DUP
        CALL    w_udot
        ZDOTQ   "bytes"
        CALL    w_cr
        ADDI2   T, 32
        RET
bad_image:
        LDA     r0, -263
        B       A, throw_r0

; recv_bytes ( a n -- ): n bytes from KEY to a on
recv_bytes:
@l:     CMPI2   T, 0
        B       LE, @d
        CALL    w_key                   ; ( a n c )
        LDR3    r0, PSP, 4
        STRB    T, r0
        INCR    r0
        STR3    r0, PSP, 4
        DROP
        DEC
        B       A, @l
@d:     DROP
        DROP
        RET

; blocks_put ( a n u -- ): n bytes from a into the blocks u, u + 1, ... (the last
; one filled up with 0), onto the card
blocks_put:
@l:     CMPI2   S, 0
        B       LE, @done
        DUP
        CALL    w_buffer                ; ( a n u buf )
        LDR3    r1, PSP, 4
        LDR3    r0, PSP, 8
        MOV2    r2, T
        LDA     r3, BLK_SIZE
        MINU2   r3, r1
        MOV2    r4, r3
@c:     CMPI2   r4, 0
        B       EQ, @z
        LDRB    r5, r0
        STRB    r5, r2
        INCR    r0
        INCR    r2
        DECR    r4
        B       A, @c
@z:     LDA     r4, BLK_SIZE
        SUB2    r4, r3
        MOVI2   r5, 0
@zz:    CMPI2   r4, 0
        B       EQ, @nx
        STRB    r5, r2
        INCR    r2
        DECR    r4
        B       A, @zz
@nx:    STR3    r0, PSP, 8
        SUB2    r1, r3
        STR3    r1, PSP, 4
        DROP
        CALL    w_update
        INC
        B       A, @l
@done:  DROP
        DROP
        DROP
        B       A, w_savebufs
        HEAD    w_receive, w_title, "RECEIVE", 7, 0, 0
        CALL    recv_image              ; ( u -- ): an image from the serial port: its
        ADDI2   T, -32                  ; payload (without the header) into blocks
        STR3    T, r30, G_RECVLEN       ; u, u + 1, ...; its length: RECEIVED
        SWAP
        ADDI2   T, 32
        SWAP
        ROT
        B       A, blocks_put
        HEAD    w_install, w_range, "INSTALL", 7, 0, 0
        PUSHL   str_boot                ; ( -- ): a boot image from the serial port
        PUSHL   4                       ; into the range BOOT (header and all): the
        CALL    range_find              ; loader boots it from the card
        CMPI2   T, 0
        B       EQ, no_range
        CALL    recv_image              ; ( entry a n ): with the header
        LDR3    r0, PSP, 4              ; does it fit?
        LDR3    r1, r0, 12
        MOVI2   r2, BLK_SHIFT + 9
        LSL2    r1, r2
        CMP2    T, r1
        B       HI, bad_image
        ROT
        LDR3    T, T, 8                 ; ( a n first )
        DUP
        PUSH
        DROP
        CALL    blocks_put
        ZDOTQ   "installed from block "
        DUP
        POP
        CALL    w_udot
        ZDOTQ   "on: reset to boot it"
        B       A, w_cr

; ================================================================ data
; the volume's ranges at first (NEW-VOLUME): name, first block, how many
VOL_DEFAULTS = 6
        .align  4
vol_default:
        .ascii  "BOOT    "
        .word   1, 255
        .ascii  "FONTS   "
        .word   256, 256
        .ascii  "SYSTEM  "
        .word   512, 512
        .ascii  "SOURCE  "
        .word   1024, 64512                 ; the sizes: NEW-VOLUME puts in the card's
        .ascii  "DIR     "                  ; the directories (source/file.fb): 1/16
        .word   65536, 0                    ; of what follows SOURCE
        .ascii  "DATA    "
        .word   65536, 0
str_boot:  .ascii "BOOT"
str_fonts: .ascii "FONTS"
str_system: .ascii "SYSTEM"

; the error messages: code, text
        .align  4
errtab: .word   -3, msg_m3
        .word   -4, msg_m4
        .word   -5, msg_m5
        .word   -6, msg_m6
        .word   -10, msg_m10
        .word   -16, msg_m16
        .word   -19, msg_m19
        .word   -22, msg_m22
        .word   -24, msg_m24
        .word   -28, msg_m28
        .word   -33, msg_m33
        .word   -34, msg_m34
        .word   -35, msg_m35
        .word   -49, msg_m49
        .word   -50, msg_m50
        .word   -59, msg_m59
        .word   -60, msg_m60
        .word   -61, msg_m61
        .word   -256, msg_m256
        .word   -257, msg_m257
        .word   -258, msg_m258
        .word   -259, msg_m259
        .word   -260, msg_m260
        .word   -261, msg_m261
        .word   -262, msg_m262
        .word   -263, msg_m263
        .word   -264, msg_m264
        .word   -265, msg_m265
        .word   -266, msg_m266
        .word   -267, msg_m267
        .word   -268, msg_m268
        .word   -269, msg_m269
        .word   -270, msg_m270
        .word   -271, msg_m271
        .word   -272, msg_m272
        .word   -273, msg_m273
        .word   -274, msg_m274
        .word   -275, msg_m275
        .word   -276, msg_m276
        .word   -277, msg_m277
        .word   -278, msg_m278
        .word   -279, msg_m279
        .word   -280, msg_m280
        .word   -281, msg_m281
        .word   -282, msg_m282
        .word   -283, msg_m283
        .word   -284, msg_m284
        .word   -285, msg_m285
        .word   -286, msg_m286
        .word   0, 0
msg_m3:   .asciiz "stack overflow"
msg_m4:   .asciiz "stack underflow"
msg_m5:   .asciiz "return stack overflow"
msg_m6:   .asciiz "return stack underflow"
msg_m10:  .asciiz "division by zero"
msg_m16:  .asciiz "a name is missing"
msg_m19:  .asciiz "name too long"
msg_m22:  .asciiz "THEN, LOOP, REPEAT or UNTIL is missing"
msg_m24:  .asciiz "invalid numeric argument"
msg_m28:  .asciiz "interrupted"
msg_m33:  .asciiz "block read error (no card?)"
msg_m34:  .asciiz "block write error"
msg_m35:  .asciiz "invalid block number"
msg_m49:  .asciiz "search-order overflow"
msg_m50:  .asciiz "search-order underflow"
msg_m59:  .asciiz "ALLOCATE: no room in the FORTH heap"
msg_m60:  .asciiz "FREE: not a block in use of the FORTH heap"
msg_m61:  .asciiz "RESIZE: no room, or not a block in use"
msg_m256: .asciiz "undefined opcode"
msg_m257: .asciiz "heap full"
msg_m258: .asciiz "unexpected interrupt"
msg_m259: .asciiz "not a source block"
msg_m260: .asciiz "no such range"
msg_m261: .asciiz "block damaged (its CRC)"
msg_m262: .asciiz "no volume (NEW-VOLUME makes one)"
msg_m263: .asciiz "bad image"
msg_m264: .asciiz "no shadow block"
msg_m265: .asciiz "a directory block (DIR shows it)"
msg_m266: .asciiz "no such file or directory"
msg_m267: .asciiz "no free directory block (the range DIR)"
msg_m268: .asciiz "that name is there already"
msg_m269: .asciiz "a directory (RMDIR removes it)"
msg_m270: .asciiz "directory not empty"
msg_m271: .asciiz "no room for it in the range"
msg_m272: .asciiz "not a program (RUN loads source blocks)"
msg_m273: .asciiz "not that kind or format"
msg_m274: .asciiz "the Lisp heap is in use (CONS, Scheme)"
msg_m275: .asciiz "LOADs nested too deep (all block buffers are being LOADed)"
msg_m276: .asciiz "Lisp stack overflow"
msg_m277: .asciiz "Lisp stack underflow"
msg_m278: .asciiz "a Scheme block (Scheme loads it: (load u), SCM-LOAD)"
msg_m279: .asciiz "the FORTH heap is in use (FREE its blocks first)"
msg_m280: .asciiz "a file is open (CLOSE-FILE it first)"
msg_m281: .asciiz "too many open files, or not an open file"
msg_m282: .asciiz "the file is in several pieces (READ-FILE reads it)"
msg_m283: .asciiz "the file is not open for that"
msg_m284: .asciiz "the directory's log is damaged or missing (range DIR)"
msg_m285: .asciiz "the PC does not send (SERIAL-GET)"
msg_m286: .asciiz "THEN, LOOP, REPEAT or UNTIL without IF, DO or BEGIN"

; the keyboard: USB key codes 0 .. KBD_KEYS - 1 to characters, the US layout; first
; without Shift, then with it (0: no character)
kbd_table:
        .byte   0, 0, 0, 0
        .ascii  "abcdefghijklmnopqrstuvwxyz"
        .ascii  "1234567890"
        .byte   13, 27, 8, 9, ' '
        .ascii  "-=[]\\#;'`,./"
        .byte   0, 0, 0, 0
        .ascii  "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        .ascii  "!@#$%^&*()"
        .byte   13, 27, 8, 9, ' '
        .ascii  "_+{}|~:\"~<>?"

; the keys without a character, USB key codes KSPEC_FIRST .. KSPEC_LAST: the bytes
; after ESC that an xterm sends for them, 4 each (0 after them; none: all 0)
KSPEC_FIRST = $3A
KSPEC_LAST  = $52
        .align  4
kbd_special:
        .byte   'O', 'P', 0, 0          ; $3A F1
        .byte   'O', 'Q', 0, 0          ; $3B F2
        .byte   'O', 'R', 0, 0          ; $3C F3
        .byte   'O', 'S', 0, 0          ; $3D F4
        .byte   '[', '1', '5', '~'      ; $3E F5
        .byte   '[', '1', '7', '~'      ; $3F F6
        .byte   '[', '1', '8', '~'      ; $40 F7
        .byte   '[', '1', '9', '~'      ; $41 F8
        .byte   '[', '2', '0', '~'      ; $42 F9
        .byte   '[', '2', '1', '~'      ; $43 F10
        .byte   '[', '2', '3', '~'      ; $44 F11
        .byte   '[', '2', '4', '~'      ; $45 F12
        .byte   0, 0, 0, 0              ; $46 Print Screen
        .byte   0, 0, 0, 0              ; $47 Scroll Lock
        .byte   0, 0, 0, 0              ; $48 Pause
        .byte   '[', '2', '~', 0        ; $49 Insert
        .byte   '[', 'H', 0, 0          ; $4A Home
        .byte   '[', '5', '~', 0        ; $4B Page Up
        .byte   '[', '3', '~', 0        ; $4C Delete
        .byte   '[', 'F', 0, 0          ; $4D End
        .byte   '[', '6', '~', 0        ; $4E Page Down
        .byte   '[', 'C', 0, 0          ; $4F Right
        .byte   '[', 'D', 0, 0          ; $50 Left
        .byte   '[', 'B', 0, 0          ; $51 Down
        .byte   '[', 'A', 0, 0          ; $52 Up

; the keypad, right after kbd_special (kbd_press reaches them from G_KSPEC): the
; characters of the keys $54 .. $63 (/ * - + Enter 1 .. 9 0 .), then, for $59 .. $63
; with Num Lock off, the key code of the same key in the middle block (0: none, 5)
kbd_keypad:
        .byte   '/', '*', '-', '+', 13
        .ascii  "1234567890."
kbd_kpnav:
        .byte   $4D, $51, $4E           ; 1 End, 2 Down, 3 Page Down
        .byte   $50, 0, $4F             ; 4 Left, 5, 6 Right
        .byte   $4A, $52, $4B           ; 7 Home, 8 Up, 9 Page Up
        .byte   $49, $4C                ; 0 Insert, . Delete

; the FORTH source COLD compiles (EVALUATE), one text: the word lists (wordlists.fs),
; the assembler (asm.fs, the vocabulary ASSEMBLER), then editor.fs, which can use the
; assembler (CODE). Each file ends with a new line, so the next starts on a line of
; its own.
        .align  4
fs_text:
        .incbin "wordlists.fs"
        .incbin "asm.fs"
        .incbin "editor.fs"
fs_end:

; the kernel's word lists: the newest word of each of their NTHREADS threads (0: none),
; for COLD, in the order of WL_FORTH .. (memmap.inc); make heads writes the lines
        .align  4
wl_init:
; @last FORTH
        .word   w_update, w_setrange, w_dotr, w_variable, w_list, w_emptybufs, w_index, w_does
        .word   w_scr, w_abortq, w_startup, w_damaged, w_repeat, w_thru, w_else, w_tick
        .word   w_shadow, w_bslashs, w_bslash2s, w_flush, w_load, w_line, w_chain, w_squote
        .word   w_pdoes, w_pabortq, w_buffer, w_blocks, w_install, w_newvolume, w_receive, w_literal
; @last COMPUTER
        .word   w_sderase, w_layerall, 0, w_scrsave, w_gxy, w_tcol, w_scrrestore, w_clockj
        .word   0, w_sdinfo, 0, 0, w_text, w_blinkrateat, w_sdinit, w_sderrors
        .word   w_trow, w_graphic, w_pixfetch, w_pixstore, w_crc32on, w_layerxyat, w_layerxy, w_tstore
        .word   w_gcol, w_cls, w_crc32, w_pline, w_pvline, w_sdcid, w_font, w_frames
; @last SYSTEM
        .word   w_fheap, w_unclosed, 0, 0, 0, w_lheap, 0, 0
        .word   0, 0, 0, w_inlmax, 0, 0, 0, 0
        .word   w_dictlim, 0, 0, 0, 0, 0, 0, 0
        .word   w_lisplim, 0, 0, w_norder, 0, 0, w_current, 0
; @last ROOT
        .word   0, 0, 0, 0, 0, 0, 0, 0
        .word   w_forthwl, 0, 0, 0, 0, 0, 0, w_words
        .word   0, 0, 0, w_rootwl, 0, 0, 0, 0
        .word   0, 0, 0, 0, 0, 0, 0, 0
