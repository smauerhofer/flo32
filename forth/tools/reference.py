#!/usr/bin/env python3
"""reference.py: the word reference of the flo32 FORTH, every word in alphabetical order.

  python tools/reference.py forth.s wordlists.fs asm.fs editor.fs source/file.fb reference.md

The kernel's words (HEAD, USERV, GLOBV in forth.s) are described in KERNEL below; the
words written in FORTH (wordlists.fs, asm.fs, editor.fs, source/file.fb: as many as
given) by the comment line in front of each of them:

    // NAME ( stack ) what it does
    // (more lines of it)
    : NAME ...      (or CREATE NAME, VARIABLE NAME, n CONSTANT NAME)

It stops with an error when a word has no description, or a description no word.
"""
import re
import sys
import textwrap

# the kernel's words: name -> (stack effect, description)
KERNEL = {

"DUP":("x -- x x","Copy the top of the stack."),
"DROP":("x --","Remove the top of the stack."),
"SWAP":("a b -- b a","Exchange the top two items."),
"OVER":("a b -- a b a","Copy the second item to the top."),
"NIP":("a b -- b","Remove the second item."),
"TUCK":("a b -- b a b","Copy the top item below the second."),
"ROT":("a b c -- b c a","Rotate the third item to the top."),
"-ROT":("a b c -- c a b","Rotate the top item down to third place."),
"2DUP":("a b -- a b a b","Copy the top pair."),
"2DROP":("a b --","Remove the top pair."),
"2SWAP":("a b c d -- c d a b","Exchange the top two pairs."),
"2OVER":("a b c d -- a b c d a b","Copy the second pair to the top."),
"?DUP":("x -- 0 | x x","Copy x only if it is not 0."),
"PICK":("xu .. x0 u -- xu .. x0 xu","Copy the u-th item (0 PICK = DUP)."),
"DEPTH":("-- n","The number of items on the parameter stack."),
">R":("x --  R: -- x","Move x to the return stack."),
"R>":("-- x  R: x --","Move x from the return stack."),
"R@":("-- x  R: x -- x","Copy the top of the return stack."),
"2>R":("a b --  R: -- a b","Move a pair to the return stack."),
"2R>":("-- a b  R: a b --","Move a pair from the return stack."),
"RDUP":("R: x -- x x","Copy the top of the return stack onto it (the opcode RDUP)."),
"RDROP":("R: x --","Remove the top of the return stack (the opcode RDROP)."),
"+":("n1 n2 -- n3","Add."),
"-":("n1 n2 -- n3","Subtract: n1 - n2."),
"AND":("x1 x2 -- x3","Bitwise and."),
"OR":("x1 x2 -- x3","Bitwise or."),
"XOR":("x1 x2 -- x3","Bitwise exclusive or."),
"INVERT":("x -- ~x","Invert all bits."),
"NEGATE":("n -- -n","Change the sign."),
"1+":("n -- n+1","Add 1."),
"1-":("n -- n-1","Subtract 1."),
"2*":("n -- n*2","Shift left by one bit."),
"2/":("n -- n/2","Arithmetic shift right by one bit (the sign is kept)."),
"CELL+":("a -- a+4","Add the size of a cell (4 bytes)."),
"CELLS":("n -- n*4","Bytes in n cells."),
"CHAR+":("a -- a+1","Add the size of a character (1 byte)."),
"CHARS":("n -- n","Bytes in n characters (no change)."),
"ABS":("n -- u","Absolute value."),
"MIN":("n1 n2 -- n","The smaller (signed)."),
"MAX":("n1 n2 -- n","The larger (signed)."),
"LSHIFT":("x u -- x'","Shift left by u bits."),
"RSHIFT":("x u -- x'","Logical shift right by u bits (0s shifted in)."),
"ARSHIFT":("x u -- x'","Arithmetic shift right by u bits (the sign shifted in)."),
"LROTATE":("x u -- x'","Rotate left by u bits (u mod 32)."),
"RROTATE":("x u -- x'","Rotate right by u bits (u mod 32)."),
"UMIN":("u1 u2 -- u","The smaller (unsigned)."),
"UMAX":("u1 u2 -- u","The larger (unsigned)."),
"PCNT":("x -- n","The number of 1 bits in x, 0 .. 32 (population count)."),
"CLZ":("x -- n","The number of leading 0 bits of x, 0 .. 32 (32 for 0)."),
"RBIT":("x -- x'","The bits of x reversed: bit 0 becomes bit 31, bit 31 bit 0."),
"LOG2":("u -- n","The number of the highest 1 bit, 31 - CLZ (-1 for 0)."),
"*":("n1 n2 -- n3","Multiply (the low 32 bits)."),
"UM*":("u1 u2 -- ud","Unsigned 32 x 32 multiply, 64-bit result."),
"M*":("n1 n2 -- d","Signed 32 x 32 multiply, 64-bit result."),
"S>D":("n -- d","Sign-extend a single to a double."),
"UM+":("u1 u2 -- u carry","Add; carry is 1 if the sum overflowed 32 bits, else 0."),
"D+":("d1 d2 -- d3","Add doubles."),
"D-":("d1 d2 -- d3","Subtract doubles: d1 - d2."),
"M+":("d n -- d'","Add a single (sign-extended) to a double."),
"DNEGATE":("d -- -d","Negate a double."),
"DABS":("d -- ud","Absolute value of a double."),
"D2*":("d -- d'","Shift a double left by one bit."),
"D2/":("d -- d'","Shift a double right by one bit, the sign kept."),
"D0=":("d -- f","True if d is 0."),
"D=":("d1 d2 -- f","True if the doubles are equal."),
"D<":("d1 d2 -- f","True if d1 < d2 (signed)."),
"DU<":("ud1 ud2 -- f","True if ud1 < ud2 (unsigned)."),
"UM/MOD":("ud u -- urem uquot","Unsigned divide of a double by a single."),
"SM/REM":("d n -- rem quot","Signed divide, symmetric (rounded toward 0)."),
"FM/MOD":("d n -- rem quot","Signed divide, floored (rounded toward minus infinity)."),
"/MOD":("n1 n2 -- rem quot","Divide (symmetric); division by 0 is THROW -10."),
"/":("n1 n2 -- quot","Divide (symmetric)."),
"MOD":("n1 n2 -- rem","Remainder (symmetric)."),
"*/MOD":("n1 n2 n3 -- rem quot","n1 * n2 / n3, the product kept in 64 bits."),
"*/":("n1 n2 n3 -- quot","n1 * n2 / n3, the product kept in 64 bits."),
"=":("x1 x2 -- f","True (-1) if equal."),
"<>":("x1 x2 -- f","True if not equal."),
"<":("n1 n2 -- f","True if n1 < n2 (signed)."),
">":("n1 n2 -- f","True if n1 > n2 (signed)."),
"<=":("n1 n2 -- f","True if n1 <= n2 (signed)."),
">=":("n1 n2 -- f","True if n1 >= n2 (signed)."),
"U<":("u1 u2 -- f","True if u1 < u2 (unsigned)."),
"U>":("u1 u2 -- f","True if u1 > u2 (unsigned)."),
"U<=":("u1 u2 -- f","True if u1 <= u2 (unsigned)."),
"U>=":("u1 u2 -- f","True if u1 >= u2 (unsigned)."),
"0=":("x -- f","True if x is 0."),
"0<>":("x -- f","True if x is not 0."),
"0<":("n -- f","True if n is negative."),
"0>":("n -- f","True if n is positive."),
"0<=":("n -- f","True if n <= 0."),
"0>=":("n -- f","True if n >= 0."),
"WITHIN":("x lo hi -- f","True if lo <= x < hi (computed as x-lo U< hi-lo, so it also works for unsigned ranges and ranges that wrap)."),
"TRUE":("-- -1","The true flag."),
"FALSE":("-- 0","The false flag."),
"BL":("-- 32","The space character."),
"@":("a -- x","Fetch a cell."),
"!":("x a --","Store a cell."),
"C@":("a -- c","Fetch a byte."),
"C!":("c a --","Store a byte."),
"+!":("n a --","Add n to the cell at a."),
"2@":("a -- x1 x2","Fetch a pair: x2 from a, x1 from a+4."),
"2!":("x1 x2 a --","Store a pair: x2 at a, x1 at a+4."),
"COUNT":("c-addr -- a n","The text and length of a counted string."),
"/STRING":("a n u -- a+u n-u","Drop u characters from the start of a string."),
"CMOVE":("from to n --","Copy n bytes, lowest address first."),
"CMOVE>":("from to n --","Copy n bytes, highest address first."),
"MOVE":("from to n --","Copy n bytes; correct even if the areas overlap."),
"FILL":("a n c --","Fill n bytes at a with c."),
"BASE":("-- a","User variable: the number base for input and output."),
"STATE":("-- a","User variable: 0 interpreting, -1 compiling."),
">IN":("-- a","User variable: the offset of the parse position in the input."),
"FRAMES":("-- a","Variable: the number of video frames since COLD (counted by the frame interrupt, VSYNC-RATE per second); JIFFIES is the same."),
"JIFFIES":("-- a","Variable: the jiffies since COLD, one each vertical sync (the frame interrupt); the same as FRAMES."),
"CLOCK-JIFFY":("-- a","Variable: the clock's jiffies into the current second (0 .. VSYNC-RATE - 1); at VSYNC-RATE it is 0 again and CLOCK + 1."),
"CLOCK":("-- a","Variable: the time of day, the seconds since midnight (0 .. 86399); 0 at COLD."),
"CLOCK-RTC":("-- a","Variable: 0, the clock counts a second each VSYNC-RATE jiffies; else the real-time clock's I2C bus (I2C-IO): a second at each tick of the DS3231's SQW (its interrupt, vector 31). RTC-LOAD sets it."),
"CONTEXT":("-- a","User variable: the search order, 8 cells; CONTEXT @ is searched first (GET-ORDER, SET-ORDER)."),
"UNCLOSED":("-- a","Two cells: how many IF and WHILE, then how many BEGIN, DO and FOR of the definition being compiled wait for their THEN, LOOP ...; : sets them to 0, ; wants them 0 (THROW -22), and a THEN, LOOP ... with none open is THROW -286. A word that compiles several AGAINs for one BEGIN corrects them."),
"INLINE-MAX":("-- a","Variable: ; marks a colon word of at most so many bytes of code to be inlined: its callers get a copy of it, no call (15 at COLD, the most; 0: none). Only words with no call, no jump, no loop and nothing on the return stack. It counts for the words compiled from then on."),
"#ORDER":("-- a","User variable: how many word lists of CONTEXT are searched (1 .. 8)."),
"CURRENT":("-- a","User variable: the word list new definitions go into (GET-CURRENT, SET-CURRENT)."),
"DICT-LIMIT!":("a --","Move the end of the dictionary and the start of the FORTH heap (ALLOCATE) to a: on a 16-byte line, HERE .. LISP-HEAP @ (else THROW -24); only while the FORTH heap is empty (else THROW -279). The Lisp heap stays. COLD sets the build's split back ($200000)."),
"LISP-LIMIT!":("a --","Move the end of the FORTH heap and the start of the Lisp heap (CONS: L, HLIM; Scheme's two spaces, which take it in halves) to a: on a 16-byte line, FORTH-HEAP @ .. $770000 (else THROW -24); only while both heaps are empty (else THROW -279, -274): for the startup block. COLD sets the build's split back ($570000: 3.5 MB FORTH heap, 2 MB Lisp heap)."),
"FORTH-HEAP":("-- a","Variable: the FORTH heap's start (DICT-LIMIT! moves it); it ends at LISP-HEAP @."),
"LISP-HEAP":("-- a","Variable: the Lisp heap's start, the FORTH heap's end (LISP-LIMIT! moves it); it ends at $770000."),
"FORTH-WORDLIST":("-- wid","The FORTH word list: the kernel's words and the rest of the system."),
"SYSTEM-WORDLIST":("-- wid","The word list SYSTEM: the system's variables (CONTEXT, #ORDER, CURRENT, VOC-LINK)."),
"GUI-CODE":("-- a","Variable: the GUI running now, by its code: 0 none, 1 LCARS (another GUI takes a code of its own). A GUI sets it when it starts and sets it to 0 when it ends (0 at COLD)."),
"GUI-XT":("-- a","Variable: the xt that starts the GUI loaded last, 0 none (at COLD). A GUI sets it when it is loaded; GUI-XT @ ?DUP IF EXECUTE THEN starts it."),
".ERROR":("n --","What THROW n means, as the prompt says it (with the word it is about), and a new line; -1: nothing. n is what CATCH gave."),
"BREAK-MS":("-- a","Variable: the break key. A program has so many ms (250 at COLD) to read a Ctrl-C as a key; else it is stopped, THROW -28. 0: no break key."),
"BREAK-OFF":("--","From here on a Ctrl-C waits: the task is in the middle of something that must be finished. Counted: as many BREAK-ONs end it, or a THROW."),
"BREAK-ON":("--","Ends one BREAK-OFF; after the last one a Ctrl-C that came meanwhile stops the task (THROW -28)."),
"MILLIS":("-- a","Variable: the milliseconds since COLD, counted by timer 0's interrupt (vector 19)."),
"ROOT-WORDLIST":("-- wid","The word list ROOT: the search order's words (FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER WORDS ...); (FIND) always searches it after the search order."),
"(SEARCH)":("a n wid -- a n 0 | xt h -1","Find the word a n in the word list wid only (not the search order, not ROOT); h its header cell (SEARCH-WORDLIST)."),
"COMPUTER-WORDLIST":("-- wid","The word list COMPUTER: the hardware's words (the screen, the SD card, the fonts, the frame counter, the clock, the device addresses); searched after FORTH."),
"DAYS":("-- a","Variable: the date, the days since 2020-01-01 (0 at COLD); + 1 when CLOCK goes from 23:59:59 to 00:00:00."),
"VSYNC-RATE":("-- a","Variable: the vertical sync rate, the jiffies a second (60): the clock counts a second each VSYNC-RATE jiffies."),
"HEX":("--","Set BASE to 16."),
"DECIMAL":("--","Set BASE to 10."),
"PAD":("-- a","A scratch buffer of the task (512 bytes for OPERATOR)."),
"SOURCE":("-- a n","The current input: address and length."),
"HERE":("-- a","The next free address of the dictionary."),
"ALLOT":("n --","Reserve n bytes of the dictionary (negative: give back)."),
"ALIGN":("--","Align HERE to a cell."),
"ALIGNED":("a -- a'","Round a up to a cell boundary."),
",":("x --","Store a cell at HERE (aligned) and advance HERE."),
"C,":("c --","Store a byte at HERE and advance HERE."),
"UNUSED":("-- u","Bytes left in the dictionary."),
">BODY":("xt -- a","The data field of a word made with CREATE."),
"EXECUTE":("xt --","Run the word xt."),
"PAUSE":("--","Let the other tasks run (round robin); returns when this task's turn comes again. With no task awake the CPU WAITs for an interrupt."),
"STOP":("--","Put the running task to sleep and PAUSE; it runs again after WAKE."),
"WAKE":("task --","Wake a task (it runs at its next turn)."),
"SLEEP":("task --","Put a task to sleep, until WAKE; a wait in MS is over then."),
"UP@":("-- task","The running task: its UP, the address of its user area + $80 (tasks.md)."),
"EMIT":("c --","Output a character through the task's 'EMIT vector (default (EMIT))."),
"KEY":("-- c","Wait for a character through the task's 'KEY vector (default (KEY))."),
"KEY?":("-- f","True if a character is waiting in the input queue."),
"(EMIT)":("c --","The default EMIT: into the serial port's output queue (sleeps while it is full) and onto the screen at the cursor. CR, LF and BS move the cursor; the text window scrolls at its bottom."),
"(KEY)":("-- c","The default KEY: the next character from the input queue (serial port and keyboard alike); sleeps, showing the cursor, while it is empty."),
"TYPE":("a n --","Output a string."),
"CR":("--","Output a new line (CR LF)."),
"SPACE":("--","Output a space."),
"SPACES":("n --","Output n spaces."),
"PAGE":("--","Clear the text window and put the cursor at its top-left; rows outside it stay."),
"AT-XY":("col row --","Move the cursor (clamped to 0..79, 0..59)."),
"TEXT-WINDOW":("top rows --","Make rows top .. top+rows-1 the text window, the rows that scroll (in hardware); then PAGE. Rows outside it keep their text and do not scroll."),
"TEXT-WINDOW@":("-- top rows","The current text window."),
"CLS":("--","Blank all 60 rows of text (a space in the current colours); the text window unscrolled, the cursor at its top."),
"CLG":("--","Fill every pixel with the current paper colour."),
"COLOURS":("-- a","Variable: the colours EMIT and T! write in, the text cell's bytes 1 .. 3: the font + LAYER ($1000 .. $3000) + BLINK ($8000), the paper << 16, the ink << 24."),
"BLINK":("--","What EMIT and T! write from now on blinks (bit 15 of COLOURS)."),
"-BLINK":("--","What EMIT and T! write from now on does not blink."),
"LAYER@":("-- n","The LAYER of what EMIT and T! write (see LAYER!)."),
"LAYER-XY@":("col row -- n","The LAYER of one 8x8 block (0 outside the screen)."),
"LAYER!":("n --","What EMIT and T! write from now on has the LAYER n (bits 13 .. 12 of COLOURS): 0 the text alone (at the start), 1 the graphics alone (the text is there, unseen), 2 the graphics over the text, 3 the ink over the graphics, the paper behind them. In 2 and 3 a pixel is mixed with what is behind it by its colour's alpha (ALPHA!; colour 0 is transparent)."),
"LAYER-XY!":("n col row --","Give one 8x8 block the LAYER n (0 .. 3, see LAYER!); its character stays."),
"LAYER-ALL":("n --","Give every block the LAYER n (0 .. 3, see LAYER!); the characters stay."),
"BLINK-RATE@":("-- n","The frames blinking characters are shown, then hidden (see BLINK-RATE!)."),
"BLINK-RATE!":("n --","Blinking characters are shown for n frames, then hidden for n (0 .. 63; 30 after the FPGA is loaded: once a second; 0: they do not blink, and the cursor stays inverted)."),
"T-ROW":("row --","Make a row of 8x8 blocks show text."),
"G-ROW":("row --","Make a row of 8x8 blocks show graphics."),
"T-COL":("col --","Make a column of blocks (all 60 rows) show text."),
"G-COL":("col --","Make a column of blocks show graphics."),
"T-XY":("col row --","Make one 8x8 block show text: 0 LAYER-XY!."),
"G-XY":("col row --","Make one 8x8 block show graphics: 1 LAYER-XY!."),
"TEXT":("--","Make the whole screen show text (every block): 0 LAYER-ALL."),
"GRAPHIC":("--","Make the whole screen show graphics (every block): 1 LAYER-ALL. After CLS, not before: CLS and every character written make their blocks text again."),
"T-WINDOW":("top rows --","A stripe of text: those rows show text and become the text window (TEXT-WINDOW, so they are cleared), every other row shows graphics."),
"T!":("c row col ink paper --","Put character c at row, col in the colours ink (foreground) and paper (background), in the current font. The row is the screen row, as with AT-XY."),
"P!":("x y colour --","Set a pixel (x 0..639, y 0..479; outside: nothing)."),
"P@":("x y -- colour","A pixel's colour (0 outside the screen)."),
"P-HLINE":("x0 x1 y colour --","Draw a horizontal line from x0 to x1 (either order), clipped to the screen."),
"P-VLINE":("x y0 y1 colour --","Draw a vertical line from y0 to y1 (either order), clipped to the screen."),
"P-LINE":("x0 y0 x1 y1 colour --","Draw a line between two points (Bresenham); pixels outside the screen are left out."),
"ACCEPT":("a n1 -- n2","Read a line of at most n1 characters into a, with echo and backspace editing; n2 is its length."),
"HOLD":("c --","Add a character in front of the number being converted (<# ... #>)."),
"<#":("--","Start converting a number to text."),
"#":("ud -- ud'","Convert one digit (in BASE)."),
"#S":("ud -- 0 0","Convert all remaining digits (at least one)."),
"#>":("ud -- a n","End the conversion: the text."),
"SIGN":("n --","Add a '-' if n is negative."),
".":("n --","Print a signed number and a space."),
"U.":("u --","Print an unsigned number and a space."),
".R":("n w --","Print a signed number right-aligned in w columns."),
"U.R":("u w --","Print an unsigned number right-aligned in w columns."),
"?":("a --","Print the cell at a."),
".S":("--","Print the stack, bottom first, without changing it."),
"DUMP":("a n --","Print n bytes from a in hex."),
"NUMBER?":("a n -- x -1 | 0","Convert a string to a number: in BASE, with - in front, $ # % prefixes for hex, decimal, binary, or 'c' for a character."),
"PARSE-NAME":("\"name\" -- a n","The next blank-delimited word of the input (length 0 at the end)."),
"PARSE":("c \"ccc<c>\" -- a n","The input up to the delimiter c (or the end)."),
"WORD":("c \"ccc<c>\" -- c-addr","Parse up to c, skipping leading c's; a counted string in the WORD buffer."),
"CHAR":("\"c\" -- c","The first character of the next word."),
"(":("\"ccc)\" --","Comment up to ')' (within a line)."),
"//":("--","Comment to the end of the line (in a block: of its 72-character line)."),
"/*":("--","C-style comment up to */, may span lines; at the terminal more lines are read until */ comes."),
".(":("\"ccc)\" --","Print the text up to ')' immediately."),
"(FIND)":("a n -- a n 0 | xt h -1","Look a name up in the search order, then in ROOT (case-insensitive); h is its header cell."),
"FIND":("c-addr -- c-addr 0 | xt 1 | xt -1","Look up a counted string: 1 immediate, -1 not."),
"'":("\"name\" -- xt","The execution token of a word (THROW -13 if not found)."),
"WORDS":("--","List the words of the first word list of the search order."),
"INTERPRET":("--","Interpret the current input until it ends."),
"EVALUATE":("a n --","Interpret a string; the previous input is restored after, also when an error ends it."),
"CATCH":("xt -- 0 | n","Run xt; 0 if it ended normally, else the THROW code, with the stack depth restored."),
"THROW":("n --","0: nothing; else return to the innermost CATCH with n (no CATCH: the message and QUIT)."),
"ABORT":("--","THROW -1: empty the stacks and go back to QUIT, silently."),
"QUIT":("--","The interpreter loop: empty the return stack, prompt '> ', read a line, interpret it under CATCH, ' ok'."),
"COLD":("--","Start FORTH again from scratch (the dictionary back to the kernel), the screen cleared."),
"HEADER":("a n --","Make a header named a n in CURRENT; HERE is its xt."),
":":("\"name\" --","Start a colon definition (hidden until ;)."),
";":("--","End a colon definition; a last call becomes a jump."),
":NONAME":("-- xt","Start a definition without a name (ended by ;); xt is its execution token."),
"IMMEDIATE":("--","Make the newest word immediate."),
"CREATE":("\"name\" --","Make a word that pushes the address of its data field."),
"VARIABLE":("\"name\" --","Make a variable (one cell, inlined when used)."),
"CONSTANT":("x \"name\" --","Make a constant."),
"DOES>":("--","In a defining word: the code after it becomes the run-time action of the words it CREATEs."),
"(DOES>)":("--","Run-time part of DOES>: point the newest CREATEd word at the code that follows."),
"[":("--","Switch to interpreting."),
"]":("--","Switch to compiling."),
"COMPILE,":("xt --","Compile a call to xt (or inline its code)."),
"LITERAL":("x --","Compile x as a literal."),
"RECURSE":("--","Compile a call of the word being defined."),
"[']":("\"name\" --","Compile the xt of name as a literal."),
"[CHAR]":("\"c\" --","Compile a character as a literal."),
"POSTPONE":("\"name\" --","Compile the compilation behaviour of name."),
"EXIT":("--","Return from the current definition."),
"IF":("f --","Run the following code only if f is true (... ELSE ... THEN)."),
"ELSE":("--","The other branch of an IF."),
"THEN":("--","End an IF."),
"BEGIN":("--","Start a loop."),
"UNTIL":("f --","Loop back to BEGIN until f is true."),
"AGAIN":("--","Loop back to BEGIN forever."),
"WHILE":("f --","In BEGIN ... WHILE ... REPEAT: leave the loop when f is false."),
"REPEAT":("--","Loop back to BEGIN."),
"DO":("limit start --","Start a counted loop."),
"?DO":("limit start --","As DO, but skip the loop if start = limit."),
"LEAVE":("--","Leave the innermost DO loop at once."),
"LOOP":("--","Add 1 to the index; loop until it reaches the limit."),
"+LOOP":("n --","Add n to the index; loop until it crosses the limit."),
"UNLOOP":("--","Drop the loop parameters (before EXIT inside a DO loop)."),
"I":("-- n","The index of the innermost loop."),
"J":("-- n","The index of the next outer loop."),
"FOR":("n --","Start a FOR ... NEXT loop: the body runs n + 1 times; R@ is the count, down to 0."),
"NEXT":("--","End a FOR loop (UNEXT when the loop fits in a 16-byte line)."),
"S\"":("\"ccc\"\" -- a n","A string; compiled into a definition, or into a buffer while interpreting: the last two are always there (of up to 341 characters each). Longer than 1024: THROW -18."),
"(S\")":("-- a n","Run-time part of S\": the string compiled after the call."),
".\"":("\"ccc\"\" --","Compile a string to print."),
"(.\")":("--","Run-time part of .\": print the string after the call."),
"ABORT\"":("f \"ccc\"\" --","If f is true: THROW -2 with the message."),
"(ABORT\")":("f --","Run-time part of ABORT\"."),
"SD-READ":("addr lba -- ior","Read the card's 512-byte block lba to addr; ior 0 if it worked."),
"SD-WRITE":("addr lba -- ior","Write 512 bytes from addr to the card's block lba."),
"CRC32":("a n -- u","The CRC-32 of n bytes from a on (as zlib's)."),
"CRC32+":("u a n -- u'","The CRC-32 u of the bytes before goes on over n bytes from a on (u 0: the first ones)."),
"SD-READS":("addr lba n -- ior","Read n of the card's 512-byte blocks from lba on to addr in one command (CMD18)."),
"SD-WRITES":("addr lba n -- ior","Write n blocks of 512 bytes from addr to the card's from lba on in one command (CMD25): about as many times faster as there are blocks, up to the bus."),
"SD-ERASE":("lba n -- ior","Tell the card that its n blocks from lba on hold nothing any more (CMD32, 33, 38)."),
"BLOCK":("u -- addr","FORTH block u (4 KB) in a buffer, read from the card if needed."),
"BUFFER":("u -- addr","A buffer for block u, not read."),
"UPDATE":("--","Mark the last BLOCK / BUFFER as changed."),
"SAVE-BUFFERS":("--","Write the changed buffers to the card."),
"EMPTY-BUFFERS":("--","Forget all buffers, changed or not."),
"FLUSH":("--","SAVE-BUFFERS, then EMPTY-BUFFERS."),
"BLK":("-- a","Variable: the block being LOADed (0: none)."),
"SCR":("-- a","Variable: the block LIST showed last (or NEW-SOURCE made)."),
"LOAD":("u --","Interpret source block u (and the blocks it CHAINs to). Its buffer is kept for it while its text is read, so a LOAD in it (and BLOCK) does not take it: LOADs nest (3 deep: 4 buffers; deeper THROW -275)."),
"THRU":("u1 u2 --","LOAD blocks u1 to u2."),
"\\S":("--","Skip the rest of the block being LOADed (at the prompt: of the line); LOAD goes on with the block it CHAINs to."),
"?\\S":("f --","`\\S` if f is true."),
"\\\\S":("--","Skip the rest of the block being LOADed and end its chain: LOAD follows no CHAIN (BLK 0); an outer LOAD or THRU goes on."),
"?\\\\S":("f --","`\\\\S` if f is true."),
"LIST":("u --","Show source block u: 56 lines of 72 characters; sets SCR."),
"NEW-SOURCE":("u --","Make block u a new, blank source block (the magic, the header cleared); sets SCR."),
"LINE":("n -- addr","Address of line n (0..55) of block SCR."),
"SD-INIT":("-- ior","Start the card (again, e.g. after changing it)."),
"SD-BLOCKS":("-- u","The card's capacity in 512-byte blocks (0: no card)."),
"BLOCKS":("-- u","The number of FORTH blocks (4 KB) on the card."),
"SD-CSD":("-- addr","The card's CSD register (16 bytes)."),
"SD-ERRORS":("-- addr","How often a CRC was wrong between the SD card and the board since `COLD`, reading or writing; each time it was done again."),
"SD-CID":("-- addr","The card's CID register (16 bytes)."),
"SD-INFO":("--","Print the card's type, capacity, maker, product, serial and date."),
"FONT":("n f --","Load font n from the card (the range FONTS) into font f (0 .. 7) of the font RAM."),
"TITLE":("addr n --","Set the title of block SCR (32 characters at most)."),
"CHAIN":("u --","LOAD of block SCR continues with block u (0: none)."),
"SHADOW":("u --","Block u documents block SCR (0: none)."),
"DOC":("u --","LIST the shadow block of block u."),
"INDEX":("from to --","One line per source block in the range: its number and title."),
"NEW-VOLUME":("addr n --","Make block 0 a new volume block named addr n, with the default ranges BOOT, FONTS, SYSTEM, SOURCE, DATA."),
"VOLUME":("--","Print the volume: its name, the startup block, the ranges."),
"RANGE":("\"name\" -- u n","First block and size of a range of the volume."),
"SET-RANGE":("u n \"name\" --","Add or change a range of the volume."),
"STARTUP":("u --","COLD loads block u at start (0: none)."),
"RECEIVE":("u --","Receive an image over the serial port; its payload goes into blocks u, u+1, ..."),
"INSTALL":("--","Receive a boot image over the serial port into the range BOOT; the loader then boots it from the card."),

"SCREEN-SAVE":("a --","The whole screen into 19,224 bytes at a: the text (60 rows of 80 cells with their LAYERs), the text window and its scroll, the cursor, the colours."),
"SCREEN-RESTORE":("a --","Put a screen saved by SCREEN-SAVE back, exactly as it was."),
"RECEIVED":("-- a","Variable: the length in bytes of the last RECEIVE's payload (a multiple of 4: the image pads it)."),
"DAMAGED?":("-- f","The block of the last BLOCK did not match its CRC when it was read (a source block, a directory block)."),
}

HEAD_RE = re.compile(r'\s*(HEAD|USERV|GLOBV)\s+\w+,\s*\w+,\s*"((?:[^"\\]|\\.)*)",\s*\d+,\s*([^,;]+)')
DOC_RE = re.compile(r'^//\s+(\S+)\s+\(\s*(.*?)\s*\)\s*(.*)$')
DEF_RE = re.compile(r'^\s*(?::\s+(\S+)|CODE\s+(\S+)|CREATE\s+(\S+)|VARIABLE\s+(\S+)|\S+\s+CONSTANT\s+(\S+)|\S+\s+\(USER\)\s+(\S+)|VOCABULARY\s+(\S+))')
# a word made by a defining word of the assembler (asm.fs) whose name ends in ':', at
# column 0: "$02 OP1: DUP,", "$84 $80 $00 LD: LDR,", "5 REG: R5"
DEFINER_RE = re.compile(r'^(?:\S+\s+){0,4}[A-Z][A-Z0-9-]*:\s+(\S+)')
# a line that sets where the definitions go: ... EDITOR DEFINITIONS, or ... SET-CURRENT
VOC_RE = re.compile(r'(\S+)\s+(?:DEFINITIONS|SET-CURRENT)\b')
FLAGS = {"0": "", "F_IMMEDIATE": "I", "F_COMPILE": "C", "F_IC": "I C"}


CHAIN_RE = re.compile(r'^\s*;\s*@chain\s+(\S+)')


def kernel_words(path):
    """(name, flags, vocabulary) of every kernel word; "; @chain X" switches the
    vocabulary (as tools/heads.py)."""
    words, voc = [], "FORTH"
    for line in open(path, encoding="latin-1"):
        c = CHAIN_RE.match(line)
        if c:
            voc = c.group(1).upper()
            continue
        m = HEAD_RE.match(line)
        if m:
            name = re.sub(r'\\(.)', r'\1', m.group(2))   # \" \\ as the assembler reads them
            flags = m.group(3).strip() if m.group(1) == "HEAD" else "0"
            words.append((name, flags, voc))
    return words


def forth_words(path):
    """(name, stack, description, vocabulary) of every word a .fs file defines."""
    lines = open(path, encoding="latin-1").read().split("\n")
    if path.endswith(".fb"):
        # source blocks (tools/blocks.py): only the text of the @block sections, not
        # the lines before the first, nor the @shadow sections (documentation)
        keep, out = False, []
        for line in lines:
            if line.startswith("@block") or line.startswith("@shadow"):
                keep = line.startswith("@block")
                out.append("")
            else:
                out.append(line if keep else "")
        lines = out
    docs, defined, voc = {}, [], "FORTH"
    k = 0
    while k < len(lines):
        m = DOC_RE.match(lines[k])
        if m:
            name, stack, text = m.group(1), m.group(2), [m.group(3)]
            k += 1
            while k < len(lines) and lines[k].startswith("//") and not DOC_RE.match(lines[k]):
                text.append(lines[k][2:].strip())
                k += 1
            docs[name.upper()] = (stack, " ".join(t for t in text if t))
            continue
        d = DEF_RE.match(lines[k])
        if not d and lines[k][:1] not in ("", " ", ":", "/"):
            d = DEFINER_RE.match(lines[k])
        if d:
            defined.append((next(g for g in d.groups() if g).upper(), voc))
        v = None   # only a line outside a definition (at column 0, not a colon definition)
        if lines[k][:1] not in ("", " ", ":", "/"):
            v = VOC_RE.search(lines[k].split("//")[0])
        if v:
            w = v.group(1).upper()
            voc = w[:-len("-WORDLIST")] if w.endswith("-WORDLIST") else w
        k += 1
    names = [n for n, _ in defined]
    missing = [n for n in names if n not in docs]
    extra = [n for n in docs if n not in names]
    if missing or extra:
        sys.exit(f"reference: {path}: no description for {missing}, no word for {extra}")
    return [(n, docs[n][0], docs[n][1], v) for n, v in defined]


def cell(s):
    return s.replace("|", "\\|")


# the tables of lisp.md that describe names, by their headings
LISP_TABLES = ("The Scheme so far", "The primitives one by one", "The hardware from Scheme",
               "Several values", "Hash tables", "String ports", "Files", "Macros",
               "Catching errors", "Tasks from Scheme", "Saving your work",
               "Changing a definition")


def scheme_words(path):
    """{name: [(how it is called, description), ...]} from the tables of lisp.md: rows
    | `name` `name2` | arguments | what it gives | block |  and  | `(name x ...)` | what |."""
    words, head = {}, ""
    for line in open(path, encoding="utf-8"):
        if line.startswith("#"):
            head = line.lstrip("#").strip()
        if head not in LISP_TABLES or not line.startswith("| `"):
            continue
        cells = [c.strip().replace("\\|", "|")
                 for c in re.split(r"(?<!\\)\|", line.strip())[1:-1]]
        prim = len(cells) == 4 and cells[3].isdigit()
        text = cells[2] if prim else cells[1]
        if len(cells) == 3 and not prim and cells[2]:   # FORTH's words for it
            text += (" " if text else "") + "FORTH: " + cells[2]
        text = re.sub(r"\[([^]]*)\]\(#[^)]*\)", r"\1", text).replace("`", "")
        called = {}
        for span in re.findall(r"`([^`]+)`", cells[0]):
            if span.startswith("("):
                called.setdefault(span[1:].split()[0].rstrip(")"), []).append(span)
            else:
                for n in span.split():
                    called.setdefault(n, [])
        for n, spans in called.items():
            if re.fullmatch(r"[^\s()'`,.\"]+", n):
                how = "  ".join(spans) or (f"({n}{' ' + cells[1] if cells[1] else ''})"
                                           if prim and "/" not in cells[1] else
                                           cells[1] if prim else "")
                words.setdefault(n, []).append((how.replace("`", ""), text))
    return words


def pages(title, entries, first, lang):
    """The entries (their lines) as @block sections of 56 lines, none over two of them."""
    out, page = [], []
    for e in entries + [None]:
        if e is None or len(page) + len(e) > 55:
            out += [f'@block title="{title}" type=doc lang={lang}', first] + page
            page = []
        page += e or []
    return out


def entry(head, text):
    """A name at column 0, what goes on is indented."""
    w = dict(width=71, break_long_words=True, break_on_hyphens=False)
    return (textwrap.wrap(head, subsequent_indent="    ", **w)
            + textwrap.wrap(text, initial_indent="  ", subsequent_indent="  ", **w))


def card_words(rows, scheme, out):
    """words.fb: the same descriptions as blocks for the card (LEDIT's Ctrl-W)."""
    long = {"": "", "F": "", "I": ", immediate", "C": ", compile only",
            "I C": ", immediate, compile only"}
    fw = [entry(f"{n} ( {s} )  {v}{long[f]}", d)
          for n, s, f, d, v in sorted(rows, key=lambda r: (r[0].upper(), r[4]))]
    sw = [entry(f"{n} {how}", d) for n in sorted(scheme) for how, d in scheme[n]]
    lines = ["words.fb: what every word does, for LEDIT's Ctrl-W, in blocks from 5400: Scheme's",
             "names first (from lisp.md), then FORTH's words (as reference.md). Made by",
             "tools/reference.py (make reference): do not change it here.",
             "  make words PORT=COM4   then on the board:  5400 RECEIVE", ""]
    lines += pages("WORDS: SCHEME", sw, "; what each name does: Ctrl-W in LEDIT", "scheme")
    lines += pages("WORDS: FORTH", fw, "\\\\S what each word does: Ctrl-W in LEDIT", "forth")
    open(out, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    print(f"reference: {out}: {len(sw)} for Scheme, {len(fw)} for FORTH")


def main():
    if len(sys.argv) < 6:
        sys.exit("usage: reference.py forth.s editor.fs [more.fs ...] lisp.md reference.md words.fb")
    fs, eds, (lisp, out, card) = sys.argv[1], sys.argv[2:-3], sys.argv[-3:]
    kw = kernel_words(fs)
    missing = [n for n, _, _ in kw if n not in KERNEL]
    extra = set(KERNEL) - {n for n, _, _ in kw}
    if missing or extra:
        sys.exit(f"reference: no description for {missing}, no word for {sorted(extra)}")
    # each row: name, stack, flags, description, vocabulary
    rows = [(n, KERNEL[n][0], FLAGS[f], KERNEL[n][1], v) for n, f, v in kw]
    for ed in eds:
        rows += [(n, s, "F", d, v) for n, s, d, v in forth_words(ed)]
    vocs = ["FORTH"] + sorted({r[4] for r in rows} - {"FORTH"})
    count = {v: sum(1 for r in rows if r[4] == v) for v in vocs}
    lines = ["# flo32 FORTH word reference", "",
             f"Every word, {len(rows)} in all, by vocabulary: "
             + ", ".join(f"{v} ({count[v]})" for v in vocs) + ".",
             "In each, the words are in alphabetical order (ASCII: symbols, then digits, then",
             "letters). Names are case-insensitive. Made by `tools/reference.py` from `forth.s`",
             "(the kernel's words), `wordlists.fs`, `asm.fs`, `editor.fs` and `source/file.fb`",
             "(the words written in FORTH: COLD compiles `wordlists.fs`, `asm.fs`, the",
             "vocabulary ASSEMBLER, and `editor.fs`, and loads `file.fb` from the card, the",
             "vocabulary FILE: marked **F**). After COLD FORTH is searched, then COMPUTER (the",
             "hardware's words), and after every search order ROOT (the search order's own",
             "words); the words of another vocabulary are found after `ALSO name` (e.g.",
             "`ALSO EDITOR`); `CODE` and `[ASM` put ASSEMBLER first (`assembler.md`).", "",
             "Flags: **I** immediate (runs while compiling), **C** compile only, **F** written in",
             "FORTH. Stack effects: `n` signed, `u` unsigned, `x` any cell, `d`/`ud` double (64",
             "bits), `f` flag (0 / -1), `a` address, `c` character, `xt` execution token,",
             "`\"name\"` parsed from the input. Screen rows 0..59, columns 0..79; pixels x",
             "0..639, y 0..479.", ""]
    for v in vocs:
        lines += [f"## {v}", "",
                  f"{count[v]} words.", "",
                  "| word | stack | flags | description |", "|---|---|---|---|"]
        for n, s, f, d, _ in sorted((r for r in rows if r[4] == v), key=lambda r: r[0].upper()):
            lines.append(f"| `{cell(n)}` | `( {cell(s)} )` | {f} | {cell(d)} |")
        lines.append("")
    open(out, "w", encoding="latin-1", newline="\n").write("\n".join(lines))
    print(f"reference: {len(rows)} words")
    card_words(rows, scheme_words(lisp), card)


if __name__ == "__main__":
    main()
