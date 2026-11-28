# mp32 FORTH word reference

Every word, 396 in all, by vocabulary: FORTH (308), EDITOR (78), SYSTEM (10).
In each, the words are in alphabetical order (ASCII: symbols, then digits, then
letters). Names are case-insensitive. Made by `tools/reference.py` from `forth.s`
(the kernel's words) and `editor.fs` (the words written in FORTH, which COLD
compiles: marked **F**). FORTH is searched after COLD; the words of another
vocabulary are found after `ALSO name` (e.g. `ALSO EDITOR`).

Flags: **I** immediate (runs while compiling), **C** compile only, **F** written in
FORTH. Stack effects: `n` signed, `u` unsigned, `x` any cell, `d`/`ud` double (64
bits), `f` flag (0 / -1), `a` address, `c` character, `xt` execution token,
`"name"` parsed from the input. Screen rows 0..59, columns 0..79; pixels x
0..639, y 0..479.

## FORTH

308 words.

| word | stack | flags | description |
|---|---|---|---|
| `!` | `( x a -- )` |  | Store a cell. |
| `#` | `( ud -- ud' )` |  | Convert one digit (in BASE). |
| `#>` | `( ud -- a n )` |  | End the conversion: the text. |
| `#S` | `( ud -- 0 0 )` |  | Convert all remaining digits (at least one). |
| `'` | `( "name" -- xt )` |  | The execution token of a word (THROW -13 if not found). |
| `(` | `( "ccc)" -- )` | I | Comment up to ')' (within a line). |
| `(.")` | `( -- )` |  | Run-time part of .": print the string after the call. |
| `(.DATE)` | `( day month year -- )` | F | a date: yyyy-mm-dd |
| `(ABORT")` | `( f -- )` |  | Run-time part of ABORT". |
| `(DOES>)` | `( -- )` |  | Run-time part of DOES>: point the newest CREATEd word at the code that follows. |
| `(EMIT)` | `( c -- )` |  | The default EMIT: into the serial port's output queue (sleeps while it is full) and onto the screen at the cursor. CR, LF and BS move the cursor; the text window scrolls at its bottom. |
| `(FIND)` | `( a n -- a n 0 \| xt h -1 )` |  | Look a name up in the search order (case-insensitive); h is its header cell. |
| `(KEY)` | `( -- c )` |  | The default KEY: the next character from the input queue (serial port and keyboard alike); sleeps, showing the cursor, while it is empty. |
| `(S")` | `( -- a n )` |  | Run-time part of S": the string compiled after the call. |
| `(VOC)` | `( wid -- )` | F | the word list wid in place of the first of the search order |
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
| `.00` | `( u -- )` | F | u in two decimal digits (with a leading 0) |
| `.0R` | `( u w -- )` | F | u in w decimal digits, with leading 0s |
| `.DATE` | `( -- )` | F | the date: yyyy-mm-dd |
| `.R` | `( n w -- )` |  | Print a signed number right-aligned in w columns. |
| `.S` | `( -- )` |  | Print the stack, bottom first, without changing it. |
| `.STAMP` | `( secs -- )` | F | a time stamp (the seconds since 1970-01-01): yyyy-mm-dd hh:mm |
| `.TIME` | `( -- )` | F | the time of day: hh:mm:ss |
| `.VOC` | `( wid -- )` | F | a word list's name (a vocabulary's, FORTH), else its address |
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
| `ALSO` | `( -- )` | F | the first of the search order twice (the next vocabulary replaces one) |
| `AND` | `( x1 x2 -- x3 )` |  | Bitwise and. |
| `APPS` | `( from to -- )` | F | the applications (source blocks of type 2) from .. to |
| `AT-XY` | `( col row -- )` |  | Move the cursor (clamped to 0..79, 0..59). |
| `BASE` | `( -- a )` |  | User variable: the number base for input and output. |
| `BEGIN` | `( -- )` | I C | Start a loop. |
| `BL` | `( -- 32 )` |  | The space character. |
| `BLK` | `( -- a )` |  | Variable: the block being LOADed (0: none). |
| `BLOCK` | `( u -- addr )` |  | FORTH block u (4 KB) in a buffer, read from the card if needed. |
| `BLOCK-TYPE` | `( n -- )` | F | the type of block SCR: 0 ordinary, 1 a part of a larger program, 2 an application |
| `BLOCK-TYPE@` | `( u -- n )` | F | the type of block u (-1: not a source block) |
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
| `DATE!` | `( day month year -- )` | F | set the date (the time stays) |
| `DATE>DAYS` | `( day month year -- days )` | F | the days since 1970-01-01 of a date |
| `DATE@` | `( -- day month year )` | F | the date |
| `DAYS>DATE` | `( days -- day month year )` | F | a date of DAYS: the days since 1970-01-01 |
| `DECIMAL` | `( -- )` |  | Set BASE to 10. |
| `DEFINITIONS` | `( -- )` | F | new definitions go into the first word list of the search order |
| `DEPTH` | `( -- n )` |  | The number of items on the parameter stack. |
| `DIGIT?` | `( c -- f )` | F | c is '0' .. '9' |
| `DO` | `( limit start -- )` | I C | Start a counted loop. |
| `DOC` | `( u -- )` |  | LIST the shadow block of block u. |
| `DOES>` | `( -- )` | I C | In a defining word: the code after it becomes the run-time action of the words it CREATEs. |
| `DROP` | `( x -- )` |  | Remove the top of the stack. |
| `DUMP` | `( a n -- )` |  | Print n bytes from a in hex. |
| `DUP` | `( x -- x x )` |  | Copy the top of the stack. |
| `EDIT` | `( u -- )` | F | edit source block u on the whole screen. F1 title / text, F2 write the block, F3 restore it from the card, F4 the next block (LOAD goes on with it), F5 F6 insert / delete a line, F7 the block's type, Page Up / Page Down the block 2 before / after, Insert insert / overwrite, F10 exit, F11 set the shadow block, F12 go to it (from a shadow block: back to its source block). The screen comes back as it was. |
| `EDITOR` | `( -- )` | F | the vocabulary of the editor's words (ED-...) |
| `EKEY` | `( -- x )` | F | the next key: a character (0 .. 255), or a key without one: K-UP, K-F1, ... (0: a sequence it does not know). ESC alone (nothing after it within 50 ms) is 27. |
| `ELSE` | `( -- )` | I C | The other branch of an IF. |
| `EMIT` | `( c -- )` |  | Output a character through the task's 'EMIT vector (default (EMIT)). |
| `EMPTY-BUFFERS` | `( -- )` |  | Forget all buffers, changed or not. |
| `ESC-CSI` | `( -- x )` | F | the rest of ESC [ ...: the number, ; and more numbers, the final byte |
| `ESC-LETTER` | `( c -- x )` | F | the key of ESC [ c or ESC O c (0: none) |
| `ESC-LETTERS` | `( -- a )` | F | EKEY's table: the keys of ESC [ c and ESC O c, c 'A' .. 'S' |
| `ESC-TABLE` | `( -- a )` | F | EKEY's table: the keys of ESC [ n ~, n 0 .. 24 (0: none) |
| `ESC-WAIT` | `( -- f )` | F | after an ESC: does another byte come (within 3 frames, 50 ms)? |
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
| `FORTH` | `( -- )` | F | the FORTH word list in place of the first of the search order |
| `FORTH-WORDLIST` | `( -- wid )` |  | The FORTH word list: the kernel's words and the rest of the system. |
| `G-COL` | `( col -- )` |  | Make a column of blocks show graphics. |
| `G-RECT` | `( x y w h colour -- )` | F | a filled rectangle: x y its top left corner, w h its size; FILL a row of it at a time |
| `G-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show graphics. |
| `G-XY` | `( col row -- )` |  | Make one 8x8 block show graphics. |
| `GET-CURRENT` | `( -- wid )` | F | the word list new definitions go into |
| `GET-ORDER` | `( -- widn .. wid1 n )` | F | the search order, wid1 searched first |
| `GRAPHIC` | `( -- )` |  | Make the whole screen show graphics (every block). |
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
| `K-DELETE` | `( -- x )` | F | the key Delete |
| `K-DOWN` | `( -- x )` | F | the key Down |
| `K-END` | `( -- x )` | F | the key End |
| `K-F1` | `( -- x )` | F | the key F1; F2 .. F12 follow it: K-F1 n + 1- is Fn |
| `K-HOME` | `( -- x )` | F | the key Home |
| `K-INSERT` | `( -- x )` | F | the key Insert |
| `K-LEFT` | `( -- x )` | F | the key Left |
| `K-NEXT` | `( -- x )` | F | the key Page Down |
| `K-PRIOR` | `( -- x )` | F | the key Page Up |
| `K-RIGHT` | `( -- x )` | F | the key Right |
| `K-UP` | `( -- x )` | F | the key Up, as EKEY gives it |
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
| `MODIFIED@` | `( u -- secs )` | F | when block u was last written: the seconds since 1970-01-01 (0: never, or not a source block) |
| `MOVE` | `( from to n -- )` |  | Copy n bytes; correct even if the areas overlap. |
| `NEGATE` | `( n -- -n )` |  | Change the sign. |
| `NEW-SOURCE` | `( u -- )` |  | Make block u a new, blank source block (the magic, the header cleared); sets SCR. |
| `NEW-VOLUME` | `( addr n -- )` |  | Make block 0 a new volume block named addr n, with the default ranges BOOT, FONTS, SYSTEM, SOURCE, DATA. |
| `NEXT` | `( -- )` | I C | End a FOR loop (UNEXT when the loop fits in a 16-byte line). |
| `NIP` | `( a b -- b )` |  | Remove the second item. |
| `NUMBER?` | `( a n -- x -1 \| 0 )` |  | Convert a string to a number: in BASE, with - in front, $ # % prefixes for hex, decimal, binary, or 'c' for a character. |
| `ONLY` | `( -- )` | F | the search order FORTH alone |
| `OR` | `( x1 x2 -- x3 )` |  | Bitwise or. |
| `ORDER` | `( -- )` | F | the search order (searched first on the left) and where definitions go |
| `OVER` | `( a b -- a b a )` |  | Copy the second item to the top. |
| `P!` | `( x y colour -- )` |  | Set a pixel (x 0..639, y 0..479; outside: nothing). |
| `P-HLINE` | `( x0 x1 y colour -- )` |  | Draw a horizontal line from x0 to x1 (either order), clipped to the screen. |
| `P-LINE` | `( x0 y0 x1 y1 colour -- )` |  | Draw a line between two points (Bresenham); pixels outside the screen are left out. |
| `P-RECT` | `( x y w h colour -- )` | F | a rectangle's outline: x y its top left corner, w h its size (nothing when w or h is below 1) |
| `P-VLINE` | `( x y0 y1 colour -- )` |  | Draw a vertical line from y0 to y1 (either order), clipped to the screen. |
| `P@` | `( x y -- colour )` |  | A pixel's colour (0 outside the screen). |
| `PAD` | `( -- a )` |  | A scratch buffer of the task (512 bytes for OPERATOR). |
| `PAGE` | `( -- )` |  | Clear the text window and put the cursor at its top-left; rows outside it stay. |
| `PARSE` | `( c "ccc<c>" -- a n )` |  | The input up to the delimiter c (or the end). |
| `PARSE-NAME` | `( "name" -- a n )` |  | The next blank-delimited word of the input (length 0 at the end). |
| `PAUSE` | `( -- )` |  | Let the other tasks run (round robin); returns when this task's turn comes again. With no task awake the CPU WAITs for an interrupt. |
| `PICK` | `( xu .. x0 u -- xu .. x0 xu )` |  | Copy the u-th item (0 PICK = DUP). |
| `POSTPONE` | `( "name" -- )` | I C | Compile the compilation behaviour of name. |
| `PREVIOUS` | `( -- )` | F | the first of the search order out (not the last one: -50) |
| `QUIT` | `( -- )` |  | The interpreter loop: empty the return stack, prompt '> ', read a line, interpret it under CATCH, ' ok'. |
| `R>` | `( -- x  R: x -- )` | C | Move x from the return stack. |
| `R@` | `( -- x  R: x -- x )` | C | Copy the top of the return stack. |
| `RANGE` | `( "name" -- u n )` |  | First block and size of a range of the volume. |
| `RDROP` | `( R: x -- )` | C | Remove the top of the return stack (the opcode RDROP). |
| `RDUP` | `( R: x -- x x )` | C | Copy the top of the return stack onto it (the opcode RDUP). |
| `RECEIVE` | `( u -- )` |  | Receive an image over the serial port; its payload goes into blocks u, u+1, ... |
| `RECURSE` | `( -- )` | I C | Compile a call of the word being defined. |
| `REPEAT` | `( -- )` | I C | Loop back to BEGIN. |
| `ROT` | `( a b c -- b c a )` |  | Rotate the third item to the top. |
| `RSHIFT` | `( x u -- x' )` |  | Logical shift right by u bits (0s shifted in). |
| `S"` | `( "ccc"" -- a n )` | I | A string; compiled into a definition, or into a buffer while interpreting. |
| `S>D` | `( n -- d )` |  | Sign-extend a single to a double. |
| `SAVE-BUFFERS` | `( -- )` |  | Write the changed buffers to the card. |
| `SCR` | `( -- a )` |  | Variable: the block LIST showed last (or NEW-SOURCE made). |
| `SCREEN-RESTORE` | `( a -- )` |  | Put a screen saved by SCREEN-SAVE back, exactly as it was. |
| `SCREEN-SAVE` | `( a -- )` |  | The whole screen into 19,944 bytes at a: the text (60 rows of 80 cells), the mode RAM, the text window and its scroll, the cursor, the colours. |
| `SD-BLOCKS` | `( -- u )` |  | The card's capacity in 512-byte blocks (0: no card). |
| `SD-CID` | `( -- addr )` |  | The card's CID register (16 bytes). |
| `SD-CSD` | `( -- addr )` |  | The card's CSD register (16 bytes). |
| `SD-INFO` | `( -- )` |  | Print the card's type, capacity, maker, product, serial and date. |
| `SD-INIT` | `( -- ior )` |  | Start the card (again, e.g. after changing it). |
| `SD-READ` | `( addr lba -- ior )` |  | Read the card's 512-byte block lba to addr; ior 0 if it worked. |
| `SD-WRITE` | `( addr lba -- ior )` |  | Write 512 bytes from addr to the card's block lba. |
| `SEARCH-WORDLIST` | `( a n wid -- 0 \| xt 1 \| xt -1 )` | F | the word a n in word list wid only: 1 immediate, -1 not |
| `SET-CURRENT` | `( wid -- )` | F | new definitions go into the word list wid |
| `SET-ORDER` | `( widn .. wid1 n -- )` | F | the search order wid1 .. widn (n -1: ONLY FORTH; more than 8: search-order overflow, -49) |
| `SET-RANGE` | `( u n "name" -- )` |  | Add or change a range of the volume. |
| `SHADOW` | `( u -- )` |  | Block u documents block SCR (0: none). |
| `SIGN` | `( n -- )` |  | Add a '-' if n is negative. |
| `SLEEP` | `( task -- )` |  | Put a task to sleep. |
| `SM/REM` | `( d n -- rem quot )` |  | Signed divide, symmetric (rounded toward 0). |
| `SOURCE` | `( -- a n )` |  | The current input: address and length. |
| `SOURCE-BLOCK?` | `( a -- f )` | F | the block (its buffer a) is a source block |
| `SPACE` | `( -- )` |  | Output a space. |
| `SPACES` | `( n -- )` |  | Output n spaces. |
| `STARTUP` | `( u -- )` |  | COLD loads block u at start (0: none). |
| `STATE` | `( -- a )` |  | User variable: 0 interpreting, -1 compiling. |
| `STOP` | `( -- )` |  | Put the running task to sleep and PAUSE; it runs again after WAKE. |
| `SWAP` | `( a b -- b a )` |  | Exchange the top two items. |
| `SYSTEM` | `( -- )` | F | the word list SYSTEM (the system's variables) in place of the first of the search order |
| `SYSTEM-WORDLIST` | `( -- wid )` |  | The word list SYSTEM: the system's variables (FRAMES, CLOCK, CONTEXT, ...). |
| `T!` | `( c row col ink paper -- )` |  | Put character c at row, col in the colours ink (foreground) and paper (background), in the current font. The row is the screen row, as with AT-XY. |
| `T-COL` | `( col -- )` |  | Make a column of blocks (all 60 rows) show text. |
| `T-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show text. |
| `T-WINDOW` | `( top rows -- )` |  | A stripe of text: those rows show text and become the text window (TEXT-WINDOW, so they are cleared), every other row shows graphics. |
| `T-XY` | `( col row -- )` |  | Make one 8x8 block show text. |
| `TEXT` | `( -- )` |  | Make the whole screen show text (every block). |
| `TEXT-WINDOW` | `( top rows -- )` |  | Make rows top .. top+rows-1 the text window, the rows that scroll (in hardware); then PAGE. Rows outside it keep their text and do not scroll. |
| `TEXT-WINDOW@` | `( -- top rows )` |  | The current text window. |
| `THEN` | `( -- )` | I C | End an IF. |
| `THROW` | `( n -- )` |  | 0: nothing; else return to the innermost CATCH with n (no CATCH: the message and QUIT). |
| `THRU` | `( u1 u2 -- )` |  | LOAD blocks u1 to u2. |
| `TIME!` | `( sec min hour -- )` | F | set the clock; the second starts now |
| `TIME&DATE` | `( -- sec min hour day month year )` | F | the time and the date of one moment: read again when midnight came between |
| `TIME@` | `( -- sec min hour )` | F | the time of day |
| `TITLE` | `( addr n -- )` |  | Set the title of block SCR (32 characters at most). |
| `TRUE` | `( -- -1 )` |  | The true flag. |
| `TUCK` | `( a b -- b a b )` |  | Copy the top item below the second. |
| `TYPE` | `( a n -- )` |  | Output a string. |
| `TYPE-INDEX` | `( from to n -- )` | F | a line for each source block from .. to of type n: its number, when it was last written, its title |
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
| `VOCABULARY` | `( "name" -- )` | F | a vocabulary: name puts its word list in place of the first of the search order |
| `VOLUME` | `( -- )` |  | Print the volume: its name, the startup block, the ranges. |
| `WAKE` | `( task -- )` |  | Wake a task (it runs at its next turn). |
| `WHILE` | `( f -- )` | I C | In BEGIN ... WHILE ... REPEAT: leave the loop when f is false. |
| `WITHIN` | `( x lo hi -- f )` |  | True if lo <= x < hi (computed as x-lo U< hi-lo, so it also works for unsigned ranges and ranges that wrap). |
| `WORD` | `( c "ccc<c>" -- c-addr )` |  | Parse up to c, skipping leading c's; a counted string in the WORD buffer. |
| `WORDLIST` | `( -- wid )` | F | a new word list, empty |
| `WORDS` | `( -- )` |  | List the words of the first word list of the search order. |
| `XOR` | `( x1 x2 -- x3 )` |  | Bitwise exclusive or. |
| `[` | `( -- )` | I | Switch to interpreting. |
| `[']` | `( "name" -- )` | I C | Compile the xt of name as a literal. |
| `[CHAR]` | `( "c" -- )` | I C | Compile a character as a literal. |
| `]` | `( -- )` |  | Switch to compiling. |

## EDITOR

78 words.

| word | stack | flags | description |
|---|---|---|---|
| `(ED-SAVE)` | `( -- )` | F | ED-BUF onto the card as block ED-BLK, then read back (its new version and CRC) |
| `ED-.0R` | `( u w -- )` | F | u in w decimal digits, with leading 0s |
| `ED-.R` | `( u w -- )` | F | u in decimal, right-aligned in w columns |
| `ED-ALL?` | `( -- a )` | F | true: draw all 56 lines next time (else the cursor's lines only) |
| `ED-ARMED?` | `( -- a )` | F | true: F10 was pressed with changes: once more ends without them |
| `ED-ASK` | `( a n u0 -- u true \| false )` | F | a number typed in the status row after the prompt a n, u0 to start with (a digit first replaces it, Backspace edits it): Enter takes it, Esc gives up |
| `ED-AT` | `( col row -- )` | F | write there next |
| `ED-ATTR` | `( -- a )` | F | the colours the editor writes in: ink << 24 + paper << 16 (font 0) |
| `ED-BACK` | `( -- )` | F | Page Up: the block 2 before (a source block's source block before it) |
| `ED-BLANK?` | `( l -- f )` | F | line l all spaces |
| `ED-BLK` | `( -- a )` | F | the block being edited |
| `ED-BRIGHT` | `( -- )` | F | write in yellow on black (the messages) |
| `ED-BS` | `( -- )` | F | backspace: the character left of the cursor out (overwrite: blank) |
| `ED-BUF` | `( -- a )` | F | the copy of the block being edited, 4 KB |
| `ED-CHANGE` | `( -- )` | F | ED-BUF was changed |
| `ED-CHANGED?` | `( -- a )` | F | true: ED-BUF has changes not written to the card |
| `ED-COL` | `( -- a )` | F | the cursor in the text: its column, 0 .. 71 |
| `ED-COLOURS` | `( ink paper -- )` | F | the colours to write in (of the palette) |
| `ED-CURSOR` | `( -- )` | F | the screen's cursor (KEY shows it) where the editor's is |
| `ED-DEL` | `( -- )` | F | the character at the cursor out, the rest of the line to the left |
| `ED-DEL-LINE` | `( -- )` | F | F6: the cursor's line out, the lines below one up |
| `ED-DIM` | `( -- )` | F | write in dark green on black |
| `ED-DONE?` | `( -- a )` | F | true: EDIT ends |
| `ED-DRAW` | `( -- )` | F | draw what changed: the rows around the text always, the lines all or only the cursor's (and the one it left) |
| `ED-DRAW-LINE` | `( l -- )` | F | draw line l (screen row l + 2) |
| `ED-EMIT` | `( c -- )` | F | the character c at ED-X ED-Y (a control code as a space; past column 79 nothing); then the next column |
| `ED-EOL` | `( -- )` | F | spaces to the end of the row |
| `ED-EXIT` | `( -- )` | F | F10: end (with changes: only when pressed twice) |
| `ED-FKEY` | `( a n u -- )` | F | the function key u in the bottom row: its number, its name |
| `ED-FLIP` | `( -- )` | F | F12: the shadow block, from a shadow block back to its source block; the cursor stays on its line and column (a shadow line documents the same line) |
| `ED-FRESH?` | `( -- a )` | F | true: ED-ASK shows its first number, the first digit replaces it |
| `ED-GO` | `( u -- )` | F | edit block u instead (refused while there are changes) |
| `ED-GO?` | `( u -- f )` | F | edit block u instead (refused while there are changes); f: done |
| `ED-HEADER` | `( -- )` | F | draw row 0 |
| `ED-HERE` | `( -- a )` | F | the cursor's character in ED-BUF |
| `ED-INS-LINE` | `( -- )` | F | F5: a blank line at the cursor, the lines below one down (the last line must be blank) |
| `ED-INSERT?` | `( -- a )` | F | true: a character goes in before the cursor, false: over it |
| `ED-INVERSE` | `( -- )` | F | write in black on green |
| `ED-KEY` | `( x -- )` | F | a key: the function keys, Insert, Page Up / Down, then the title's or the text's keys |
| `ED-KEYS` | `( -- )` | F | draw row 59 |
| `ED-LAST` | `( a n -- u )` | F | the index after the last character (not a space) of a n |
| `ED-LINE` | `( l -- a )` | F | line l of ED-BUF |
| `ED-LOAD` | `( u -- )` | F | block u into ED-BUF (not a source block: a new one), the cursor at its start; SCR = u |
| `ED-LOOP` | `( -- )` | F | draw, wait for a key, do it; until F10 |
| `ED-MSG` | `( -- a )` | F | the message in the status row: its address and length (2 cells) |
| `ED-NEW` | `( u -- )` | F | ED-BUF a new source block u: the magic, the header 0 (an even block: its shadow block u + 1), the title and the text blank |
| `ED-NEXT-TYPE` | `( -- )` | F | F7: the block's type, the next one: 0 ordinary, 1 a part, 2 an application, 0 again |
| `ED-NORMAL` | `( -- )` | F | write in green on black |
| `ED-OLDROW` | `( -- a )` | F | the cursor's line when it was drawn last |
| `ED-ON` | `( -- )` | F | Page Down: the block 2 after |
| `ED-PARTNER` | `( -- u )` | F | where F12 goes: the shadow block, or with none the other block of the pair (even u: u + 1, odd u: u - 1) |
| `ED-PRINTABLE?` | `( x -- f )` | F | a character that goes into the text (32 .. 126, 160 .. 255) |
| `ED-PUT` | `( c -- )` | F | a character at the cursor (inserted or over it), the cursor on |
| `ED-RESTORE` | `( -- )` | F | F3: the block again as it is on the card (the changes lost) |
| `ED-ROW` | `( -- a )` | F | the cursor in the text: its line, 0 .. 55 |
| `ED-RULER` | `( -- )` | F | draw row 1 |
| `ED-RULER-CHAR` | `( i -- c )` | F | the ruler over column i: the tens, + at the fives, dots |
| `ED-SAVE` | `( -- )` | F | F2: write the block |
| `ED-SAY` | `( a n -- )` | F | the message to show in the status row (until the next key) |
| `ED-SCREEN` | `( -- a )` | F | the screen as EDIT found it (SCREEN-SAVE), 19,944 bytes |
| `ED-SET` | `( a n u0 offset -- )` | F | F4, F11: ask for a block number (u0 to start with), into the header at offset (a change only when it differs) |
| `ED-SHADOW-U0` | `( -- u )` | F | F11 starts with: the shadow block; none: an even block u + 1 |
| `ED-SHADOW?` | `( -- f )` | F | the block is a shadow block: odd and no shadow block of its own |
| `ED-SHADOW@` | `( -- u )` | F | the shadow block in ED-BUF's header (0: none) |
| `ED-SPACES` | `( n -- )` | F | n spaces (none for n < 1) |
| `ED-STAMP` | `( secs -- )` | F | a time stamp (the seconds since 1970-01-01): yyyy-mm-dd hh:mm |
| `ED-STATUS` | `( -- )` | F | draw row 58 |
| `ED-T-DEL` | `( -- )` | F | the title's character at the cursor out, the rest to the left |
| `ED-TCOL` | `( -- a )` | F | the cursor in the title: 0 .. 31 |
| `ED-TEXT-KEY` | `( x -- )` | F | a key for the text |
| `ED-TITLE` | `( -- a )` | F | the title in ED-BUF (32 characters) |
| `ED-TITLE-COL` | `( -- a )` | F | the screen column of the title's first character (ED-HEADER sets it) |
| `ED-TITLE-KEY` | `( x -- )` | F | a key for the title (always over the character) |
| `ED-TITLE?` | `( -- a )` | F | true: the keys go to the title, false: to the text |
| `ED-TYPE` | `( a n -- )` | F | a string with ED-EMIT |
| `ED-TYPE-NAME` | `( n -- a n )` | F | the name of a block type, 5 characters |
| `ED-X` | `( -- a )` | F | where the editor writes next: the column |
| `ED-Y` | `( -- a )` | F | where the editor writes next: the row |

## SYSTEM

10 words.

| word | stack | flags | description |
|---|---|---|---|
| `#ORDER` | `( -- a )` |  | User variable: how many word lists of CONTEXT are searched (1 .. 8). |
| `CLOCK` | `( -- a )` |  | Variable: the time of day, the seconds since midnight (0 .. 86399); 0 at COLD. |
| `CLOCK-JIFFY` | `( -- a )` |  | Variable: the clock's jiffies into the current second (0 .. VSYNC-RATE - 1); at VSYNC-RATE it is 0 again and CLOCK + 1. |
| `CONTEXT` | `( -- a )` |  | User variable: the search order, 8 cells; CONTEXT @ is searched first (GET-ORDER, SET-ORDER). |
| `CURRENT` | `( -- a )` |  | User variable: the word list new definitions go into (GET-CURRENT, SET-CURRENT). |
| `DAYS` | `( -- a )` |  | Variable: the date, the days since 1970-01-01 (0 at COLD); + 1 when CLOCK goes from 23:59:59 to 00:00:00. |
| `FRAMES` | `( -- a )` |  | Variable: the number of video frames since COLD (counted by the frame interrupt, VSYNC-RATE per second); JIFFIES is the same. |
| `JIFFIES` | `( -- a )` |  | Variable: the jiffies since COLD, one each vertical sync (the frame interrupt); the same as FRAMES. |
| `VOC-LINK` | `( -- a )` | F | the newest vocabulary's body (0: none); each body links to the one before |
| `VSYNC-RATE` | `( -- a )` |  | Variable: the vertical sync rate, the jiffies a second (60): the clock counts a second each VSYNC-RATE jiffies. |
