# mp32 FORTH word reference

Every word of the kernel (`forth.s`), 246 in all, in alphabetical order (ASCII:
symbols, then digits, then letters). Names are case-insensitive.

Flags: **I** immediate (runs while compiling), **C** compile only. Stack effects:
`n` signed, `u` unsigned, `x` any cell, `d`/`ud` double (64 bits), `f` flag (0 / -1),
`a` address, `c` character, `xt` execution token, `"name"` parsed from the input.
Screen rows 0..59, columns 0..79; pixels x 0..639, y 0..479.

| word | stack | flags | description |
|---|---|---|---|
| `!` | `( x a -- )` |  | Store a cell. |
| `#` | `( ud -- ud' )` |  | Convert one digit (in BASE). |
| `#>` | `( ud -- a n )` |  | End the conversion: the text. |
| `#S` | `( ud -- 0 0 )` |  | Convert all remaining digits (at least one). |
| `'` | `( "name" -- xt )` |  | The execution token of a word (THROW -13 if not found). |
| `(` | `( "ccc)" -- )` | I | Comment up to ')' (within a line). |
| `(.")` | `( -- )` |  | Run-time part of .": print the string after the call. |
| `(ABORT")` | `( f -- )` |  | Run-time part of ABORT". |
| `(DOES>)` | `( -- )` |  | Run-time part of DOES>: point the newest CREATEd word at the code that follows. |
| `(EMIT)` | `( c -- )` |  | The default EMIT: into the serial port's output queue (sleeps while it is full) and onto the screen at the cursor. CR, LF and BS move the cursor; the text window scrolls at its bottom. |
| `(FIND)` | `( a n -- a n 0 \| xt h -1 )` |  | Look a name up in the search order (case-insensitive); h is its header cell. |
| `(KEY)` | `( -- c )` |  | The default KEY: the next character from the input queue (serial port and keyboard alike); sleeps, showing the cursor, while it is empty. |
| `(S")` | `( -- a n )` |  | Run-time part of S": the string compiled after the call. |
| `*` | `( n1 n2 -- n3 )` |  | Multiply (the low 32 bits). |
| `*/` | `( n1 n2 n3 -- quot )` |  | n1 * n2 / n3, the product kept in 64 bits. |
| `*/MOD` | `( n1 n2 n3 -- rem quot )` |  | n1 * n2 / n3, the product kept in 64 bits. |
| `+` | `( n1 n2 -- n3 )` |  | Add. |
| `+!` | `( n a -- )` |  | Add n to the cell at a. |
| `+LOOP` | `( n -- )` | I C | Add n to the index; loop until it crosses the limit. |
| `,` | `( x -- )` |  | Store a cell at HERE (aligned) and advance HERE. |
| `-` | `( n1 n2 -- n3 )` |  | Subtract: n1 - n2. |
| `-ROT` | `( a b c -- c a b )` |  | Rotate the top item down to third place. |
| `.` | `( n -- )` |  | Print a signed number and a space. |
| `."` | `( "ccc"" -- )` | I C | Compile a string to print. |
| `.(` | `( "ccc)" -- )` | I | Print the text up to ')' immediately. |
| `.R` | `( n w -- )` |  | Print a signed number right-aligned in w columns. |
| `.S` | `( -- )` |  | Print the stack, bottom first, without changing it. |
| `/` | `( n1 n2 -- quot )` |  | Divide (symmetric). |
| `/*` | `( -- )` | I | C-style comment up to */, may span lines; at the terminal more lines are read until */ comes. |
| `//` | `( -- )` | I | Comment to the end of the line (in a block: of its 72-character line). |
| `/MOD` | `( n1 n2 -- rem quot )` |  | Divide (symmetric); division by 0 is THROW -10. |
| `/STRING` | `( a n u -- a+u n-u )` |  | Drop u characters from the start of a string. |
| `0<` | `( n -- f )` |  | True if n is negative. |
| `0<=` | `( n -- f )` |  | True if n <= 0. |
| `0<>` | `( x -- f )` |  | True if x is not 0. |
| `0=` | `( x -- f )` |  | True if x is 0. |
| `0>` | `( n -- f )` |  | True if n is positive. |
| `0>=` | `( n -- f )` |  | True if n >= 0. |
| `1+` | `( n -- n+1 )` |  | Add 1. |
| `1-` | `( n -- n-1 )` |  | Subtract 1. |
| `2!` | `( x1 x2 a -- )` |  | Store a pair: x2 at a, x1 at a+4. |
| `2*` | `( n -- n*2 )` |  | Shift left by one bit. |
| `2/` | `( n -- n/2 )` |  | Arithmetic shift right by one bit (the sign is kept). |
| `2>R` | `( a b --  R: -- a b )` | C | Move a pair to the return stack. |
| `2@` | `( a -- x1 x2 )` |  | Fetch a pair: x2 from a, x1 from a+4. |
| `2DROP` | `( a b -- )` |  | Remove the top pair. |
| `2DUP` | `( a b -- a b a b )` |  | Copy the top pair. |
| `2OVER` | `( a b c d -- a b c d a b )` |  | Copy the second pair to the top. |
| `2R>` | `( -- a b  R: a b -- )` | C | Move a pair from the return stack. |
| `2SWAP` | `( a b c d -- c d a b )` |  | Exchange the top two pairs. |
| `:` | `( "name" -- )` |  | Start a colon definition (hidden until ;). |
| `;` | `( -- )` | I C | End a colon definition; a last call becomes a jump. |
| `<` | `( n1 n2 -- f )` |  | True if n1 < n2 (signed). |
| `<#` | `( -- )` |  | Start converting a number to text. |
| `<=` | `( n1 n2 -- f )` |  | True if n1 <= n2 (signed). |
| `<>` | `( x1 x2 -- f )` |  | True if not equal. |
| `=` | `( x1 x2 -- f )` |  | True (-1) if equal. |
| `>` | `( n1 n2 -- f )` |  | True if n1 > n2 (signed). |
| `>=` | `( n1 n2 -- f )` |  | True if n1 >= n2 (signed). |
| `>BODY` | `( xt -- a )` |  | The data field of a word made with CREATE. |
| `>IN` | `( -- a )` |  | User variable: the offset of the parse position in the input. |
| `>R` | `( x --  R: -- x )` | C | Move x to the return stack. |
| `?` | `( a -- )` |  | Print the cell at a. |
| `?DO` | `( limit start -- )` | I C | As DO, but skip the loop if start = limit. |
| `?DUP` | `( x -- 0 \| x x )` |  | Copy x only if it is not 0. |
| `@` | `( a -- x )` |  | Fetch a cell. |
| `ABORT` | `( -- )` |  | THROW -1: empty the stacks and go back to QUIT, silently. |
| `ABORT"` | `( f "ccc"" -- )` | I C | If f is true: THROW -2 with the message. |
| `ABS` | `( n -- u )` |  | Absolute value. |
| `ACCEPT` | `( a n1 -- n2 )` |  | Read a line of at most n1 characters into a, with echo and backspace editing; n2 is its length. |
| `AGAIN` | `( -- )` | I C | Loop back to BEGIN forever. |
| `ALIGN` | `( -- )` |  | Align HERE to a cell. |
| `ALIGNED` | `( a -- a' )` |  | Round a up to a cell boundary. |
| `ALLOT` | `( n -- )` |  | Reserve n bytes of the dictionary (negative: give back). |
| `AND` | `( x1 x2 -- x3 )` |  | Bitwise and. |
| `AT-XY` | `( col row -- )` |  | Move the cursor (clamped to 0..79, 0..59). |
| `BASE` | `( -- a )` |  | User variable: the number base for input and output. |
| `BEGIN` | `( -- )` | I C | Start a loop. |
| `BL` | `( -- 32 )` |  | The space character. |
| `BLK` | `( -- a )` |  | Variable: the block being LOADed (0: none). |
| `BLOCK` | `( u -- addr )` |  | FORTH block u (4 KB) in a buffer, read from the card if needed. |
| `BLOCKS` | `( -- u )` |  | The number of FORTH blocks (4 KB) on the card. |
| `BUFFER` | `( u -- addr )` |  | A buffer for block u, not read. |
| `C!` | `( c a -- )` |  | Store a byte. |
| `C,` | `( c -- )` |  | Store a byte at HERE and advance HERE. |
| `C@` | `( a -- c )` |  | Fetch a byte. |
| `CATCH` | `( xt -- 0 \| n )` |  | Run xt; 0 if it ended normally, else the THROW code, with the stack depth restored. |
| `CELL+` | `( a -- a+4 )` |  | Add the size of a cell (4 bytes). |
| `CELLS` | `( n -- n*4 )` |  | Bytes in n cells. |
| `CHAIN` | `( u -- )` |  | LOAD of block SCR continues with block u (0: none). |
| `CHAR` | `( "c" -- c )` |  | The first character of the next word. |
| `CHAR+` | `( a -- a+1 )` |  | Add the size of a character (1 byte). |
| `CHARS` | `( n -- n )` |  | Bytes in n characters (no change). |
| `CLG` | `( -- )` |  | Fill every pixel with the current paper colour. |
| `CLS` | `( -- )` |  | Blank all 60 rows of text (a space in the current colours); the text window unscrolled, the cursor at its top. |
| `CMOVE` | `( from to n -- )` |  | Copy n bytes, lowest address first. |
| `CMOVE>` | `( from to n -- )` |  | Copy n bytes, highest address first. |
| `COLD` | `( -- )` |  | Start FORTH again from scratch (the dictionary back to the kernel). |
| `COMPILE,` | `( xt -- )` |  | Compile a call to xt (or inline its code). |
| `CONSTANT` | `( x "name" -- )` |  | Make a constant. |
| `COUNT` | `( c-addr -- a n )` |  | The text and length of a counted string. |
| `CR` | `( -- )` |  | Output a new line (CR LF). |
| `CREATE` | `( "name" -- )` |  | Make a word that pushes the address of its data field. |
| `DECIMAL` | `( -- )` |  | Set BASE to 10. |
| `DEPTH` | `( -- n )` |  | The number of items on the parameter stack. |
| `DO` | `( limit start -- )` | I C | Start a counted loop. |
| `DOC` | `( u -- )` |  | LIST the shadow block of block u. |
| `DOES>` | `( -- )` | I C | In a defining word: the code after it becomes the run-time action of the words it CREATEs. |
| `DROP` | `( x -- )` |  | Remove the top of the stack. |
| `DUMP` | `( a n -- )` |  | Print n bytes from a in hex. |
| `DUP` | `( x -- x x )` |  | Copy the top of the stack. |
| `ELSE` | `( -- )` | I C | The other branch of an IF. |
| `EMIT` | `( c -- )` |  | Output a character through the task's 'EMIT vector (default (EMIT)). |
| `EMPTY-BUFFERS` | `( -- )` |  | Forget all buffers, changed or not. |
| `EVALUATE` | `( a n -- )` |  | Interpret a string; the previous input is restored after. |
| `EXECUTE` | `( xt -- )` |  | Run the word xt. |
| `EXIT` | `( -- )` | I C | Return from the current definition. |
| `FALSE` | `( -- 0 )` |  | The false flag. |
| `FILL` | `( a n c -- )` |  | Fill n bytes at a with c. |
| `FIND` | `( c-addr -- c-addr 0 \| xt 1 \| xt -1 )` |  | Look up a counted string: 1 immediate, -1 not. |
| `FLUSH` | `( -- )` |  | SAVE-BUFFERS, then EMPTY-BUFFERS. |
| `FM/MOD` | `( d n -- rem quot )` |  | Signed divide, floored (rounded toward minus infinity). |
| `FONT` | `( n f -- )` |  | Load font n from the card (the range FONTS) into font f of the font RAM. |
| `FOR` | `( n -- )` | I C | Start a FOR ... NEXT loop: the body runs n + 1 times; R@ is the count, down to 0. |
| `FRAMES` | `( -- a )` |  | Variable: the number of video frames since COLD (counted by the frame interrupt, 60 per second). |
| `G-ALL` | `( -- )` |  | Make the whole screen show graphics. |
| `G-COL` | `( col -- )` |  | Make a column of blocks show graphics. |
| `G-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show graphics. |
| `G-XY` | `( col row -- )` |  | Make one 8x8 block show graphics. |
| `HEADER` | `( a n -- )` |  | Make a header named a n in CURRENT; HERE is its xt. |
| `HERE` | `( -- a )` |  | The next free address of the dictionary. |
| `HEX` | `( -- )` |  | Set BASE to 16. |
| `HOLD` | `( c -- )` |  | Add a character in front of the number being converted (<# ... #>). |
| `I` | `( -- n )` | C | The index of the innermost loop. |
| `IF` | `( f -- )` | I C | Run the following code only if f is true (... ELSE ... THEN). |
| `IMMEDIATE` | `( -- )` |  | Make the newest word immediate. |
| `INDEX` | `( from to -- )` |  | One line per source block in the range: its number and title. |
| `INSTALL` | `( -- )` |  | Receive a boot image over the serial port into the range BOOT; the loader then boots it from the card. |
| `INTERPRET` | `( -- )` |  | Interpret the current input until it ends. |
| `INVERT` | `( x -- ~x )` |  | Invert all bits. |
| `J` | `( -- n )` | C | The index of the next outer loop. |
| `KEY` | `( -- c )` |  | Wait for a character through the task's 'KEY vector (default (KEY)). |
| `KEY?` | `( -- f )` |  | True if a character is waiting in the input queue. |
| `LEAVE` | `( -- )` | I C | Leave the innermost DO loop at once. |
| `LINE` | `( n -- addr )` |  | Address of line n (0..55) of block SCR. |
| `LIST` | `( u -- )` |  | Show source block u: 56 lines of 72 characters; sets SCR. |
| `LITERAL` | `( x -- )` | I C | Compile x as a literal. |
| `LOAD` | `( u -- )` |  | Interpret source block u (and the blocks it CHAINs to). |
| `LOOP` | `( -- )` | I C | Add 1 to the index; loop until it reaches the limit. |
| `LSHIFT` | `( x u -- x' )` |  | Shift left by u bits. |
| `M*` | `( n1 n2 -- d )` |  | Signed 32 x 32 multiply, 64-bit result. |
| `MAX` | `( n1 n2 -- n )` |  | The larger (signed). |
| `MIN` | `( n1 n2 -- n )` |  | The smaller (signed). |
| `MOD` | `( n1 n2 -- rem )` |  | Remainder (symmetric). |
| `MOVE` | `( from to n -- )` |  | Copy n bytes; correct even if the areas overlap. |
| `NEGATE` | `( n -- -n )` |  | Change the sign. |
| `NEW-SOURCE` | `( u -- )` |  | Make block u a new, blank source block (the magic, the header cleared); sets SCR. |
| `NEW-VOLUME` | `( addr n -- )` |  | Make block 0 a new volume block named addr n, with the default ranges BOOT, FONTS, SYSTEM, SOURCE, DATA. |
| `NEXT` | `( -- )` | I C | End a FOR loop (UNEXT when the loop fits in a 16-byte line). |
| `NIP` | `( a b -- b )` |  | Remove the second item. |
| `NUMBER?` | `( a n -- x -1 \| 0 )` |  | Convert a string to a number: in BASE, with - in front, $ # % prefixes for hex, decimal, binary, or 'c' for a character. |
| `OR` | `( x1 x2 -- x3 )` |  | Bitwise or. |
| `OVER` | `( a b -- a b a )` |  | Copy the second item to the top. |
| `P!` | `( x y colour -- )` |  | Set a pixel (x 0..639, y 0..479; outside: nothing). |
| `P-HLINE` | `( x0 x1 y colour -- )` |  | Draw a horizontal line from x0 to x1 (either order), clipped to the screen. |
| `P-LINE` | `( x0 y0 x1 y1 colour -- )` |  | Draw a line between two points (Bresenham); pixels outside the screen are left out. |
| `P-VLINE` | `( x y0 y1 colour -- )` |  | Draw a vertical line from y0 to y1 (either order), clipped to the screen. |
| `P@` | `( x y -- colour )` |  | A pixel's colour (0 outside the screen). |
| `PAD` | `( -- a )` |  | A scratch buffer of the task (512 bytes for OPERATOR). |
| `PAGE` | `( -- )` |  | Clear the text window and put the cursor at its top-left; rows outside it stay. |
| `PARSE` | `( c "ccc<c>" -- a n )` |  | The input up to the delimiter c (or the end). |
| `PARSE-NAME` | `( "name" -- a n )` |  | The next blank-delimited word of the input (length 0 at the end). |
| `PAUSE` | `( -- )` |  | Let the other tasks run (round robin); returns when this task's turn comes again. With no task awake the CPU WAITs for an interrupt. |
| `PICK` | `( xu .. x0 u -- xu .. x0 xu )` |  | Copy the u-th item (0 PICK = DUP). |
| `POSTPONE` | `( "name" -- )` | I C | Compile the compilation behaviour of name. |
| `QUIT` | `( -- )` |  | The interpreter loop: empty the return stack, prompt '> ', read a line, interpret it under CATCH, ' ok'. |
| `R>` | `( -- x  R: x -- )` | C | Move x from the return stack. |
| `R@` | `( -- x  R: x -- x )` | C | Copy the top of the return stack. |
| `RANGE` | `( "name" -- u n )` |  | First block and size of a range of the volume. |
| `RECEIVE` | `( u -- )` |  | Receive an image over the serial port; its payload goes into blocks u, u+1, ... |
| `RECURSE` | `( -- )` | I C | Compile a call of the word being defined. |
| `REPEAT` | `( -- )` | I C | Loop back to BEGIN. |
| `ROT` | `( a b c -- b c a )` |  | Rotate the third item to the top. |
| `RSHIFT` | `( x u -- x' )` |  | Logical shift right by u bits (0s shifted in). |
| `S"` | `( "ccc"" -- a n )` | I | A string; compiled into a definition, or into a buffer while interpreting. |
| `S>D` | `( n -- d )` |  | Sign-extend a single to a double. |
| `SAVE-BUFFERS` | `( -- )` |  | Write the changed buffers to the card. |
| `SCR` | `( -- a )` |  | Variable: the block LIST showed last (or NEW-SOURCE made). |
| `SD-BLOCKS` | `( -- u )` |  | The card's capacity in 512-byte blocks (0: no card). |
| `SD-CID` | `( -- addr )` |  | The card's CID register (16 bytes). |
| `SD-CSD` | `( -- addr )` |  | The card's CSD register (16 bytes). |
| `SD-INFO` | `( -- )` |  | Print the card's type, capacity, maker, product, serial and date. |
| `SD-INIT` | `( -- ior )` |  | Start the card (again, e.g. after changing it). |
| `SD-READ` | `( addr lba -- ior )` |  | Read the card's 512-byte block lba to addr; ior 0 if it worked. |
| `SD-WRITE` | `( addr lba -- ior )` |  | Write 512 bytes from addr to the card's block lba. |
| `SET-RANGE` | `( u n "name" -- )` |  | Add or change a range of the volume. |
| `SHADOW` | `( u -- )` |  | Block u documents block SCR (0: none). |
| `SIGN` | `( n -- )` |  | Add a '-' if n is negative. |
| `SLEEP` | `( task -- )` |  | Put a task to sleep. |
| `SM/REM` | `( d n -- rem quot )` |  | Signed divide, symmetric (rounded toward 0). |
| `SOURCE` | `( -- a n )` |  | The current input: address and length. |
| `SPACE` | `( -- )` |  | Output a space. |
| `SPACES` | `( n -- )` |  | Output n spaces. |
| `STARTUP` | `( u -- )` |  | COLD loads block u at start (0: none). |
| `STATE` | `( -- a )` |  | User variable: 0 interpreting, -1 compiling. |
| `STOP` | `( -- )` |  | Put the running task to sleep and PAUSE; it runs again after WAKE. |
| `SWAP` | `( a b -- b a )` |  | Exchange the top two items. |
| `T!` | `( c row col ink paper -- )` |  | Put character c at row, col in the colours ink (foreground) and paper (background), in the current font. The row is the screen row, as with AT-XY. |
| `T-ALL` | `( -- )` |  | Make the whole screen show text. |
| `T-COL` | `( col -- )` |  | Make a column of blocks (all 60 rows) show text. |
| `T-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show text. |
| `T-WINDOW` | `( top rows -- )` |  | A stripe of text: those rows show text and become the text window (TEXT-WINDOW, so they are cleared), every other row shows graphics. |
| `T-XY` | `( col row -- )` |  | Make one 8x8 block show text. |
| `TEXT-WINDOW` | `( top rows -- )` |  | Make rows top .. top+rows-1 the text window, the rows that scroll (in hardware); then PAGE. Rows outside it keep their text and do not scroll. |
| `TEXT-WINDOW@` | `( -- top rows )` |  | The current text window. |
| `THEN` | `( -- )` | I C | End an IF. |
| `THROW` | `( n -- )` |  | 0: nothing; else return to the innermost CATCH with n (no CATCH: the message and QUIT). |
| `THRU` | `( u1 u2 -- )` |  | LOAD blocks u1 to u2. |
| `TITLE` | `( addr n -- )` |  | Set the title of block SCR (32 characters at most). |
| `TRUE` | `( -- -1 )` |  | The true flag. |
| `TUCK` | `( a b -- b a b )` |  | Copy the top item below the second. |
| `TYPE` | `( a n -- )` |  | Output a string. |
| `U.` | `( u -- )` |  | Print an unsigned number and a space. |
| `U.R` | `( u w -- )` |  | Print an unsigned number right-aligned in w columns. |
| `U<` | `( u1 u2 -- f )` |  | True if u1 < u2 (unsigned). |
| `U<=` | `( u1 u2 -- f )` |  | True if u1 <= u2 (unsigned). |
| `U>` | `( u1 u2 -- f )` |  | True if u1 > u2 (unsigned). |
| `U>=` | `( u1 u2 -- f )` |  | True if u1 >= u2 (unsigned). |
| `UM*` | `( u1 u2 -- ud )` |  | Unsigned 32 x 32 multiply, 64-bit result. |
| `UM/MOD` | `( ud u -- urem uquot )` |  | Unsigned divide of a double by a single. |
| `UNLOOP` | `( -- )` | C | Drop the loop parameters (before EXIT inside a DO loop). |
| `UNTIL` | `( f -- )` | I C | Loop back to BEGIN until f is true. |
| `UNUSED` | `( -- u )` |  | Bytes left in the dictionary. |
| `UPDATE` | `( -- )` |  | Mark the last BLOCK / BUFFER as changed. |
| `VARIABLE` | `( "name" -- )` |  | Make a variable (one cell, inlined when used). |
| `VOLUME` | `( -- )` |  | Print the volume: its name, the startup block, the ranges. |
| `WAKE` | `( task -- )` |  | Wake a task (it runs at its next turn). |
| `WHILE` | `( f -- )` | I C | In BEGIN ... WHILE ... REPEAT: leave the loop when f is false. |
| `WITHIN` | `( x lo hi -- f )` |  | True if lo <= x < hi (computed as x-lo U< hi-lo, so it also works for unsigned ranges and ranges that wrap). |
| `WORD` | `( c "ccc<c>" -- c-addr )` |  | Parse up to c, skipping leading c's; a counted string in the WORD buffer. |
| `WORDS` | `( -- )` |  | List the words of the first word list of the search order. |
| `XOR` | `( x1 x2 -- x3 )` |  | Bitwise exclusive or. |
| `[` | `( -- )` | I | Switch to interpreting. |
| `[']` | `( "name" -- )` | I C | Compile the xt of name as a literal. |
| `[CHAR]` | `( "c" -- )` | I C | Compile a character as a literal. |
| `]` | `( -- )` |  | Switch to compiling. |
