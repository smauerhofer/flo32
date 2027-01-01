# flo32 FORTH word reference

Every word, 1572 in all, by vocabulary: FORTH (423), ASSEMBLER (317), COMPUTER (282), EDITOR (102), FILE (392), ROOT (11), SYSTEM (45).
In each, the words are in alphabetical order (ASCII: symbols, then digits, then
letters). Names are case-insensitive. Made by `tools/reference.py` from `forth.s`
(the kernel's words), `wordlists.fs`, `asm.fs`, `editor.fs` and `source/file.fb`
(the words written in FORTH: COLD compiles `wordlists.fs`, `asm.fs`, the
vocabulary ASSEMBLER, and `editor.fs`, and loads `file.fb` from the card, the
vocabulary FILE: marked **F**). After COLD FORTH is searched, then COMPUTER (the
hardware's words), and after every search order ROOT (the search order's own
words); the words of another vocabulary are found after `ALSO name` (e.g.
`ALSO EDITOR`); `CODE` and `[ASM` put ASSEMBLER first (`assembler.md`).

Flags: **I** immediate (runs while compiling), **C** compile only, **F** written in
FORTH. Stack effects: `n` signed, `u` unsigned, `x` any cell, `d`/`ud` double (64
bits), `f` flag (0 / -1), `a` address, `c` character, `xt` execution token,
`"name"` parsed from the input. Screen rows 0..59, columns 0..79; pixels x
0..639, y 0..479.

## FORTH

423 words.

| word | stack | flags | description |
|---|---|---|---|
| `!` | `( x a -- )` |  | Store a cell. |
| `#` | `( ud -- ud' )` |  | Convert one digit (in BASE). |
| `#>` | `( ud -- a n )` |  | End the conversion: the text. |
| `#S` | `( ud -- 0 0 )` |  | Convert all remaining digits (at least one). |
| `#USER` | `( -- a )` | F | Variable: the next free offset from UP in the user area (USER) |
| `'` | `( "name" -- xt )` |  | The execution token of a word (THROW -13 if not found). |
| `'LSP` | `( -- a )` | F | User variable: LSP, the Lisp stack's pointer, while the task does not run; PAUSE keeps it, with LSPL and LSPH |
| `'LSTACK` | `( -- a )` | F | User variable: the Lisp stack's memory when it came from the FORTH heap (Scheme's LISP-STACK), 0 when not: KILL FREEs it with the task |
| `(` | `( "ccc)" -- )` | I | Comment up to ')' (within a line). |
| `(.")` | `( -- )` |  | Run-time part of .": print the string after the call. |
| `(ABORT")` | `( f -- )` |  | Run-time part of ABORT". |
| `(DOES>)` | `( -- )` |  | Run-time part of DOES>: point the newest CREATEd word at the code that follows. |
| `(EMIT)` | `( c -- )` |  | The default EMIT: into the serial port's output queue (sleeps while it is full) and onto the screen at the cursor. CR, LF and BS move the cursor; the text window scrolls at its bottom. |
| `(FIND)` | `( a n -- a n 0 \| xt h -1 )` |  | Look a name up in the search order, then in ROOT (case-insensitive); h is its header cell. |
| `(HALTED)` | `( -- )` | F | a task's code when there is none: asleep for good |
| `(KEY)` | `( -- c )` |  | The default KEY: the next character from the input queue (serial port and keyboard alike); sleeps, showing the cursor, while it is empty. |
| `(S")` | `( -- a n )` |  | Run-time part of S": the string compiled after the call. |
| `(SEARCH)` | `( a n wid -- a n 0 \| xt h -1 )` |  | Find the word a n in the word list wid only (not the search order, not ROOT); h its header cell (SEARCH-WORDLIST). |
| `(SKIP)` | `( -- )` | F | the input skipped up to the [ELSE] or [THEN] of this [IF] (the ones of [IF]s in between skipped with them), or to its end |
| `(TASK)` | `( bufs "name" -- task )` | F | CREATE name with a task area from the FORTH heap (ALLOCATE): the user area, bufs bytes of buffers, a return stack and a parameter stack of 1 KB each; S0, R0, its name set, the task put into the ring after OPERATOR. name gives the task's UP |
| `(UNHOOK)` | `( task a -- task )` | F | the cell at a, when it names the task, 0 |
| `(USER)` | `( off "name" -- )` | F | a user variable at UP + off: name gives its address in the running task's user area |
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
| `-TRAILING` | `( a n -- a n' )` | F | the string without the spaces (and control characters) at its end |
| `.` | `( n -- )` |  | Print a signed number and a space. |
| `."` | `( "ccc"" -- )` | I C | Compile a string to print. |
| `.(` | `( "ccc)" -- )` | I | Print the text up to ')' immediately. |
| `.ERROR` | `( n -- )` |  | What THROW n means, as the prompt says it (with the word it is about), and a new line; -1: nothing. n is what CATCH gave. |
| `.FORMATS` | `( -- )` | F | the kinds and the formats: the kind, its name, the format, its name (the extension EXT>KIND takes) |
| `.MEMORY` | `( -- )` | F | the dictionary, the FORTH heap (its blocks in use and their bytes, the bytes free, the largest free block) and the Lisp heap (what CONS took) |
| `.NAME` | `( xt -- )` | F | the name of a word |
| `.R` | `( n w -- )` |  | Print a signed number right-aligned in w columns. |
| `.S` | `( -- )` |  | Print the stack, bottom first, without changing it. |
| `.TASK` | `( task -- )` | F | one line: the task's name, awake or asleep, its Lisp stack |
| `.TASKS` | `( -- )` | F | the ring, from OPERATOR: each task's name, awake or asleep; * the running one |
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
| `2CONSTANT` | `( x1 x2 "name" -- )` | F | name gives x1 x2 (a double: d 2CONSTANT name) |
| `2DROP` | `( a b -- )` |  | Remove the top pair. |
| `2DUP` | `( a b -- a b a b )` |  | Copy the top pair. |
| `2OVER` | `( a b c d -- a b c d a b )` |  | Copy the second pair to the top. |
| `2R>` | `( -- a b  R: a b -- )` | C | Move a pair from the return stack. |
| `2SWAP` | `( a b c d -- c d a b )` |  | Exchange the top two pairs. |
| `2VARIABLE` | `( "name" -- )` | F | name gives the address of two cells, 0 (for 2@ 2!) |
| `:` | `( "name" -- )` |  | Start a colon definition (hidden until ;). |
| `:NONAME` | `( -- xt )` |  | Start a definition without a name (ended by ;); xt is its execution token. |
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
| `?\S` | `( f -- )` |  | `\S` if f is true. |
| `?\\S` | `( f -- )` |  | `\\S` if f is true. |
| `@` | `( a -- x )` |  | Fetch a cell. |
| `ABORT` | `( -- )` |  | THROW -1: empty the stacks and go back to QUIT, silently. |
| `ABORT"` | `( f "ccc"" -- )` | I C | If f is true: THROW -2 with the message. |
| `ABS` | `( n -- u )` |  | Absolute value. |
| `ACCEPT` | `( a n1 -- n2 )` |  | Read a line of at most n1 characters into a, with echo and backspace editing; n2 is its length. |
| `ACTIVATE` | `( task -- )` | F | the rest of the definition becomes the task's code, on its empty stacks; it starts at its next turn (awake). When the code ends, the task sleeps for good. Not for the running task |
| `ADD-FILE` | `( u n len kind format "path" -- )` | F | a new entry: blocks u .. u + n - 1 that are on the card already, len bytes; kind -1: kind and format by the name's extension, .MP3: sound, MP3 |
| `ADD-SOURCE` | `( u -- )` | F | a new entry in the current directory for the program from source block u: its title the name (spaces and / as -), its type the kind, its language the format, blocks u .. S-LAST, shadow blocks counted (not a source block: -259, no title: -16, the name there already: -268) |
| `AGAIN` | `( -- )` | I C | Loop back to BEGIN forever. |
| `ALIGN` | `( -- )` |  | Align HERE to a cell. |
| `ALIGNED` | `( a -- a' )` |  | Round a up to a cell boundary. |
| `ALLOCATE` | `( u -- a ior )` | F | u bytes of the FORTH heap, at a (on a 16-byte line; not cleared); ior 0, else -59 (no room: a is 0). The first free block that is large enough is taken |
| `ALLOT` | `( n -- )` |  | Reserve n bytes of the dictionary (negative: give back). |
| `AND` | `( x1 x2 -- x3 )` |  | Bitwise and. |
| `APPEND-FILE` | `( a n -- fileid ior )` | F | a file open to write on at its end; a new one, if it is not there. Only its end is copied, however long it is |
| `APPS` | `( from to -- )` | F | the applications (source blocks of type 2) from .. to |
| `ARSHIFT` | `( x u -- x' )` |  | Arithmetic shift right by u bits (the sign shifted in). |
| `ASSEMBLER` | `( -- )` | F | the vocabulary of the assembler's words (the registers, the conditions, the instructions): CODE and [ASM put it first in the search order |
| `AT-XY` | `( col row -- )` |  | Move the cursor (clamped to 0..79, 0..59). |
| `BASE` | `( -- a )` |  | User variable: the number base for input and output. |
| `BEGIN` | `( -- )` | I C | Start a loop. |
| `BIN` | `( fam -- fam )` | F | the standard's: all files are bytes here |
| `BL` | `( -- 32 )` |  | The space character. |
| `BLK` | `( -- a )` |  | Variable: the block being LOADed (0: none). |
| `BLOCK` | `( u -- addr )` |  | FORTH block u (4 KB) in a buffer, read from the card if needed. |
| `BLOCK-FORMAT!` | `( n -- )` | F | the format of block SCR, the language of its text: 0 FORTH (LOAD), 1 Scheme (its (load u), SCM-LOAD; LOAD refuses it: -278) |
| `BLOCK-FORMAT@` | `( u -- n )` | F | the format of block u (-1: not a source block) |
| `BLOCK-TYPE!` | `( n -- )` | F | the type of block SCR: 0 ordinary, 1 a part of a larger program, 2 an application, 4 documentation |
| `BLOCK-TYPE@` | `( u -- n )` | F | the type of block u (-1: not a source block) |
| `BLOCKS` | `( -- u )` |  | The number of FORTH blocks (4 KB) on the card. |
| `BREAK-OFF` | `( -- )` |  | From here on a Ctrl-C waits: the task is in the middle of something that must be finished. Counted: as many BREAK-ONs end it, or a THROW. |
| `BREAK-ON` | `( -- )` |  | Ends one BREAK-OFF; after the last one a Ctrl-C that came meanwhile stops the task (THROW -28). |
| `BUFFER` | `( u -- addr )` |  | A buffer for block u, not read. |
| `BUILD` | `( task -- )` | F | its user area again: asleep, the stacks empty with their limits (from S0 and R0: a parameter stack of 1 KB, a return stack of 1 KB), BASE 10, HLD, no CATCH, no wait in MS, no BREAK-OFF, no Lisp stack (one from the FORTH heap FREEd: 'LSTACK); the search order, 'KEY and 'EMIT as OPERATOR's |
| `C!` | `( c a -- )` |  | Store a byte. |
| `C,` | `( c -- )` |  | Store a byte at HERE and advance HERE. |
| `C-UPPER` | `( c -- c' )` | F | a small letter as a capital, any other character as it is |
| `C@` | `( a -- c )` |  | Fetch a byte. |
| `CASE` | `( -- 0 )` | F | the start of a CASE .. ENDCASE (compiling) |
| `CAT` | `( "path" -- )` | F | a text file on the screen |
| `CATCH` | `( xt -- 0 \| n )` |  | Run xt; 0 if it ended normally, else the THROW code, with the stack depth restored. |
| `CD` | `( "path" -- )` | F | the current directory the one of the path (CD / the root, CD .. the one above) |
| `CD..` | `( -- )` | F | the current directory the one above |
| `CELL+` | `( a -- a+4 )` |  | Add the size of a cell (4 bytes). |
| `CELLS` | `( n -- n*4 )` |  | Bytes in n cells. |
| `CHAIN` | `( u -- )` |  | LOAD of block SCR continues with block u (0: none). |
| `CHAR` | `( "c" -- c )` |  | The first character of the next word. |
| `CHAR+` | `( a -- a+1 )` |  | Add the size of a character (1 byte). |
| `CHARS` | `( n -- n )` |  | Bytes in n characters (no change). |
| `CLEAN` | `( -- )` | F | DATA tidied up: small files out of 4 MB that are hardly used, then the free 4 MB erased for good, as far as files ever were (no UNDELETE of what was deleted before). Not while a file is open (-280), nor when changes in the log were lost (-284: see DF; files may be missing in the table, their bytes would be erased) |
| `CLOSE-FILE` | `( fileid -- ior )` | F | what was written counts from now on |
| `CLZ` | `( x -- n )` |  | The number of leading 0 bits of x, 0 .. 32 (32 for 0). |
| `CMOVE` | `( from to n -- )` |  | Copy n bytes, lowest address first. |
| `CMOVE>` | `( from to n -- )` |  | Copy n bytes, highest address first. |
| `CODE` | `( "name" -- )` | F | a word written in flo32 code: its code starts at a line, ASSEMBLER first in the search order, until END-CODE or END-INLINE |
| `COLD` | `( -- )` |  | Start FORTH again from scratch (the dictionary back to the kernel), the screen cleared. |
| `COMPILE,` | `( xt -- )` |  | Compile a call to xt (or inline its code). |
| `COMPUTER` | `( -- )` | F | the word list COMPUTER (the hardware's words) in place of the first of the search order |
| `COMPUTER-WORDLIST` | `( -- wid )` |  | The word list COMPUTER: the hardware's words (the screen, the SD card, the fonts, the frame counter, the clock, the device addresses); searched after FORTH. |
| `CONSTANT` | `( x "name" -- )` |  | Make a constant. |
| `COUNT` | `( c-addr -- a n )` |  | The text and length of a counted string. |
| `CP` | `( "from" "to" -- )` | F | a copy of a file, or of a directory with all that is in it (then "to" must be new: -268) |
| `CR` | `( -- )` |  | Output a new line (CR LF). |
| `CREATE` | `( "name" -- )` |  | Make a word that pushes the address of its data field. |
| `CREATE-FILE` | `( a n fam -- fileid ior )` | F | a new file whose size is not known: it grows by 4 MB, what is too much is free when it is closed |
| `D+` | `( d1 d2 -- d3 )` |  | Add doubles. |
| `D-` | `( d1 d2 -- d3 )` |  | Subtract doubles: d1 - d2. |
| `D.` | `( d -- )` | F | print a signed double and a space |
| `D.R` | `( d n -- )` | F | print a signed double right-aligned in n columns |
| `D0=` | `( d -- f )` |  | True if d is 0. |
| `D2*` | `( d -- d' )` |  | Shift a double left by one bit. |
| `D2/` | `( d -- d' )` |  | Shift a double right by one bit, the sign kept. |
| `D<` | `( d1 d2 -- f )` |  | True if d1 < d2 (signed). |
| `D=` | `( d1 d2 -- f )` |  | True if the doubles are equal. |
| `D>S` | `( d -- n )` | F | a double as a single (its low cell) |
| `DABS` | `( d -- ud )` |  | Absolute value of a double. |
| `DAMAGED?` | `( -- f )` |  | The block of the last BLOCK did not match its CRC when it was read (a source block, a directory block). |
| `DECIMAL` | `( -- )` |  | Set BASE to 10. |
| `DELETE` | `( "path" -- )` | F | a file away; a directory: -269 (RMDIR) |
| `DELETE-FILE` | `( a n -- ior )` | F | a file away (UNDELETE brings it back) |
| `DEPTH` | `( -- n )` |  | The number of items on the parameter stack. |
| `DF` | `( -- )` | F | the files and directories, what they take of DATA, what is free behind them, the log |
| `DIGIT?` | `( c -- f )` | F | c is '0' .. '9' |
| `DIR` | `( -- )` | F | the current directory: its path, then a line for each entry, directories first, by name: name, kind, format, first block, blocks, bytes, when written; a new line at the end |
| `DMAX` | `( d1 d2 -- d )` | F | the larger double (signed) |
| `DMIN` | `( d1 d2 -- d )` | F | the smaller double (signed) |
| `DNEGATE` | `( d -- -d )` |  | Negate a double. |
| `DO` | `( limit start -- )` | I C | Start a counted loop. |
| `DOC` | `( u -- )` |  | LIST the shadow block of block u. |
| `DOES>` | `( -- )` | I C | In a defining word: the code after it becomes the run-time action of the words it CREATEs. |
| `DROP` | `( x -- )` |  | Remove the top of the stack. |
| `DU<` | `( ud1 ud2 -- f )` |  | True if ud1 < ud2 (unsigned). |
| `DUMP` | `( a n -- )` |  | Print n bytes from a in hex. |
| `DUP` | `( x -- x x )` |  | Copy the top of the stack. |
| `EDIT` | `( u -- )` | F | edit source block u on the whole screen. F1 title / text, F2 write the block, F3 restore it from the card, F4 the next block (LOAD goes on with it), F5 F6 insert / delete a line, F7 the block's type, F9 its language, Page Up / Page Down the block 2 before / after, Insert insert / overwrite, F10 go to the shadow block (from a shadow block: back to its source block), F11 set the shadow block, F12 exit. A click of the mouse's left button puts the cursor on the character under the pointer (the text or the title); a click on a function key in the bottom row (or PgUp, Dn) is that key; the wheel moves the cursor 3 lines up or down. The screen and the mouse come back as they were. A directory block (FILE): -265, it is not changed. |
| `EDITOR` | `( -- )` | F | the vocabulary of the editor's words (ED-...) |
| `EKEY` | `( -- x )` | F | the next key: a character (0 .. 255), or a key without one: K-UP, K-F1, ... (0: a sequence it does not know). ESC alone (nothing after it within 50 ms) is 27. |
| `ELSE` | `( -- )` | I C | The other branch of an IF. |
| `EMIT` | `( c -- )` |  | Output a character through the task's 'EMIT vector (default (EMIT)). |
| `EMPTY-BUFFERS` | `( -- )` |  | Forget all buffers, changed or not. |
| `ENDCASE` | `( 0 orig .. -- )` | F | at run time ( x -- ): the end of the CASE; x (no OF matched) dropped |
| `ENDOF` | `( orig -- orig' )` | F | the end of an OF's part: on after the ENDCASE |
| `ESC-CSI` | `( -- x )` | F | the rest of ESC [ ...: the number, ; and more numbers, the final byte |
| `ESC-LETTER` | `( c -- x )` | F | the key of ESC [ c or ESC O c (0: none) |
| `ESC-LETTERS` | `( -- a )` | F | EKEY's table: the keys of ESC [ c and ESC O c, c 'A' .. 'S' |
| `ESC-TABLE` | `( -- a )` | F | EKEY's table: the keys of ESC [ n ~, n 0 .. 24 (0: none) |
| `ESC-WAIT` | `( -- f )` | F | after an ESC: does another byte come (within 3 frames, 50 ms)? |
| `EVALUATE` | `( a n -- )` |  | Interpret a string; the previous input is restored after, also when an error ends it. |
| `EXECUTE` | `( xt -- )` |  | Run the word xt. |
| `EXIT` | `( -- )` | I C | Return from the current definition. |
| `FALSE` | `( -- 0 )` |  | The false flag. |
| `FILE` | `( unpacked )` | F | , its name |
| `FILE-CRC` | `( "path" -- u )` | F | the CRC-32 of a file, read from the card |
| `FILE-POSITION` | `( fileid -- ud ior )` | F | where the next byte is read |
| `FILE-SIZE` | `( fileid -- ud ior )` | F | the length in bytes |
| `FILL` | `( a n c -- )` |  | Fill n bytes at a with c. |
| `FIND` | `( c-addr -- c-addr 0 \| xt 1 \| xt -1 )` |  | Look up a counted string: 1 immediate, -1 not. |
| `FIND-FILES` | `( "text" -- )` | F | the paths of all files and directories on the card that have the text in their names, by name, a directory's with / after it; then how many |
| `FIND-TEXT` | `( "text<end of line>" -- )` | F | all text files on the card with the text (the rest of the line) in them: the path, the lines with their numbers; then how many lines in how many files |
| `FLUSH` | `( -- )` |  | SAVE-BUFFERS, then EMPTY-BUFFERS. |
| `FLUSH-FILE` | `( fileid -- ior )` | F | as CLOSE-FILE, but it stays open |
| `FM/MOD` | `( d n -- rem quot )` |  | Signed divide, floored (rounded toward minus infinity). |
| `FOR` | `( n -- )` | I C | Start a FOR ... NEXT loop: the body runs n + 1 times; R@ is the count, down to 0. |
| `FREE` | `( a -- ior )` | F | the block of ALLOCATE at a back to the FORTH heap, joined with its free neighbours; ior 0, else -60 (a is not a block in use) |
| `FREE-RANGE` | `( n kind -- u )` | F | n blocks in a row that no file has, in SOURCE for kinds below 16, else in DATA (none: -271); ADD-FILE makes them a file |
| `GET` | `( facility -- )` | F | own the facility: at once when it is free or ours, else PAUSE until it is |
| `GET-CURRENT` | `( -- wid )` | F | the word list new definitions go into |
| `GET-FILE` | `( size "path" -- )` | F | a file of size bytes from the PC, fast (tools/put.py: SERIAL-GET); one with that path is replaced when the new one is complete |
| `HALT` | `( task -- )` | F | the task stops for good: its code becomes (HALTED), at its next turn |
| `HEADER` | `( a n -- )` |  | Make a header named a n in CURRENT; HERE is its xt. |
| `HEAP-CHECK` | `( -- b \| 0 )` | F | the first block of the FORTH heap whose header is not whole (0: none, the heap is sound) |
| `HEAP-STATS` | `( -- used n free big )` | F | the FORTH heap: the bytes of data in its n blocks in use, the bytes free and the largest free block's (up to a damaged block: HEAP-CHECK) |
| `HERE` | `( -- a )` |  | The next free address of the dictionary. |
| `HEX` | `( -- )` |  | Set BASE to 16. |
| `HIS` | `( task user -- a )` | F | that task's copy of a user variable: TIMER BASE HIS @ |
| `HOLD` | `( c -- )` |  | Add a character in front of the number being converted (<# ... #>). |
| `I` | `( -- n )` | C | The index of the innermost loop. |
| `IF` | `( f -- )` | I C | Run the following code only if f is true (... ELSE ... THEN). |
| `IMMEDIATE` | `( -- )` |  | Make the newest word immediate. |
| `IN-PLACE` | `( fam -- fam' )` | F | OPEN-FILE: what is written goes over the old bytes at once, not into a new copy that counts when the file is closed: for large files of which little changes |
| `INCLUDE` | `( "path" -- )` | F | INCLUDED, the path after it |
| `INCLUDED` | `( a n -- )` | F | FORTH text in a file: each line interpreted (up to 255 characters) |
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
| `K-WHEEL-DOWN` | `( -- x )` | F | the same, downwards |
| `K-WHEEL-UP` | `( -- x )` | F | what programs that wait for a key or the mouse give for a click of the wheel upwards (ED-WAIT, LCARS's EVENT; no key's code) |
| `KEY` | `( -- c )` |  | Wait for a character through the task's 'KEY vector (default (KEY)). |
| `KEY?` | `( -- f )` |  | True if a character is waiting in the input queue. |
| `KEYS` | `( -- a )` | F | Facility: the input (the keyboard, the serial port) |
| `KILL` | `( task -- )` | F | the task out of the ring, its area and its Lisp stack ('LSTACK) back to the FORTH heap (FREE): it never runs again. Not OPERATOR, not the running task. KEY's and EMIT's waits and the facilities it holds are let go. Its name stays, but names no task any more: FORGET it or make it again (TASK) |
| `L0` | `( -- a )` | F | User variable: the end of the task's Lisp stack, where it is empty (0: the task has none). Scheme's L-STACK sets it, its GC scans every task's stack |
| `LEAVE` | `( -- )` | I C | Leave the innermost DO loop at once. |
| `LINE` | `( n -- addr )` |  | Address of line n (0..55) of block SCR. |
| `LINK` | `( -- a )` | F | User variable: the next task's UP; the tasks are a ring through it |
| `LISP-USED` | `( -- u size n )` | F | the Lisp heap: the bytes CONS (and Scheme's ALLOC) took of size; n 1: the whole heap is one space (HLIM at its end), n 2: Scheme's, the space in use, half of it (HEAP-INIT) |
| `LIST` | `( u -- )` |  | Show source block u: 56 lines of 72 characters; sets SCR. |
| `LITERAL` | `( x -- )` | I C | Compile x as a literal. |
| `LOAD` | `( u -- )` |  | Interpret source block u (and the blocks it CHAINs to). Its buffer is kept for it while its text is read, so a LOAD in it (and BLOCK) does not take it: LOADs nest (3 deep: 4 buffers; deeper THROW -275). |
| `LOAD-ERROR` | `( -- u n )` | F | where the last LOAD ended with an error: the source block (0: it had none) and how far its text was read (>IN; 0: not known) |
| `LOAD-FILE` | `( "path" -- a u )` | F | a whole file into memory (ALLOCATE; FREE the address after it) |
| `LOG2` | `( u -- n )` |  | The number of the highest 1 bit, 31 - CLZ (-1 for 0). |
| `LOOP` | `( -- )` | I C | Add 1 to the index; loop until it reaches the limit. |
| `LROTATE` | `( x u -- x' )` |  | Rotate left by u bits (u mod 32). |
| `LS` | `( "path" -- )` | F | the names in a directory, sorted as DIR does, in columns, a directory's with / after it, then a new line (no path: the current directory; not a directory: -266) |
| `LSHIFT` | `( x u -- x' )` |  | Shift left by u bits. |
| `M*` | `( n1 n2 -- d )` |  | Signed 32 x 32 multiply, 64-bit result. |
| `M+` | `( d n -- d' )` |  | Add a single (sign-extended) to a double. |
| `MAX` | `( n1 n2 -- n )` |  | The larger (signed). |
| `MIN` | `( n1 n2 -- n )` |  | The smaller (signed). |
| `MKDIR` | `( "path" -- )` | F | a new directory, empty (there already: -268) |
| `MOD` | `( n1 n2 -- rem )` |  | Remainder (symmetric). |
| `MODIFIED@` | `( u -- secs )` | F | when block u was last written: the seconds since 2020-01-01 (0: never, or not a source block) |
| `MOVE` | `( from to n -- )` |  | Copy n bytes; correct even if the areas overlap. |
| `MV` | `( "from" "to" -- )` | F | an entry gets another path |
| `NEGATE` | `( n -- -n )` |  | Change the sign. |
| `NEW-FILE` | `( size a n -- fileid ior )` | F | a new file of a known size: all its blocks in one row at once, open to write (and read). A file with that path stays as it is until CLOSE-FILE, then this one is the file |
| `NEW-SOURCE` | `( u -- )` |  | Make block u a new, blank source block (the magic, the header cleared); sets SCR. |
| `NEW-VOLUME` | `( addr n -- )` |  | Make block 0 a new volume block named addr n, with the default ranges BOOT, FONTS, SYSTEM, SOURCE, DATA. |
| `NEXT` | `( -- )` | I C | End a FOR loop (UNEXT when the loop fits in a 16-byte line). |
| `NIP` | `( a b -- b )` |  | Remove the second item. |
| `NO-SCHEME` | `( -- )` | F | for the startup block: no Lisp heap. LISP-LIMIT! at its end ($770000, HEAP_END), so the FORTH heap has all the free memory after the dictionary; a CONS traps at once (-257), Scheme's LOAD refuses (its heap too small). THROW -279 / -274 when a heap is in use already (as LISP-LIMIT!) |
| `NUMBER?` | `( a n -- x -1 \| 0 )` |  | Convert a string to a number: in BASE, with - in front, $ # % prefixes for hex, decimal, binary, or 'c' for a character. |
| `OF` | `( -- orig )` | F | at run time ( x1 x2 -- \| x1 ): x1 = x2: both dropped, the part up to ENDOF runs; else x1 stays, on to the next OF |
| `OPEN` | `( "path" -- u n len kind format )` | F | a file's first block, how many blocks, its length in bytes, kind, format (none: -266; in several pieces: -282) |
| `OPEN-FILE` | `( a n fam -- fileid ior )` | F | a file that is there |
| `OPERATOR` | `( -- task )` | F | the task COLD makes: the interpreter on the screen and the serial port; its user area is in the system area, at SYSTEM + $1A00 (memmap.inc; until 2026-12-15 at SYSTEM + $1000) |
| `OR` | `( x1 x2 -- x3 )` |  | Bitwise or. |
| `OVER` | `( a b -- a b a )` |  | Copy the second item to the top. |
| `PAD` | `( -- a )` |  | A scratch buffer of the task (512 bytes for OPERATOR). |
| `PAGE` | `( -- )` |  | Clear the text window and put the cursor at its top-left; rows outside it stay. |
| `PARSE` | `( c "ccc<c>" -- a n )` |  | The input up to the delimiter c (or the end). |
| `PARSE-NAME` | `( "name" -- a n )` |  | The next blank-delimited word of the input (length 0 at the end). |
| `PAUSE` | `( -- )` |  | Let the other tasks run (round robin); returns when this task's turn comes again. With no task awake the CPU WAITs for an interrupt. |
| `PCNT` | `( x -- n )` |  | The number of 1 bits in x, 0 .. 32 (population count). |
| `PICK` | `( xu .. x0 u -- xu .. x0 xu )` |  | Copy the u-th item (0 PICK = DUP). |
| `PLAY` | `( "path" -- )` | F | a sound, through a ring of 64 KB and the banks (SND-START), so without gaps; a key or a click stops it. PCM, the flo32's own format: 16-bit samples, signed, the low byte first, at SAMPLE-RATE; stereo when its second cell is 2 (SET-SIZE): left, right, left, ... WAV: 8 to 32 bits, not packed, at any rate. MP3 |
| `POSTPONE` | `( "name" -- )` | I C | Compile the compilation behaviour of name. |
| `PWD` | `( -- )` | F | the current directory's path |
| `QUIT` | `( -- )` |  | The interpreter loop: empty the return stack, prompt '> ', read a line, interpret it under CATCH, ' ok'. |
| `R/O` | `( -- fam )` | F | OPEN-FILE: only to read |
| `R/W` | `( -- fam )` | F | OPEN-FILE: to read and to write |
| `R0` | `( -- a )` | F | User variable: RSP when the return stack is empty |
| `R>` | `( -- x  R: x -- )` | C | Move x from the return stack. |
| `R@` | `( -- x  R: x -- x )` | C | Copy the top of the return stack. |
| `RANGE` | `( "name" -- u n )` |  | First block and size of a range of the volume. |
| `RBIT` | `( x -- x' )` |  | The bits of x reversed: bit 0 becomes bit 31, bit 31 bit 0. |
| `RDROP` | `( R: x -- )` | C | Remove the top of the return stack (the opcode RDROP). |
| `RDUP` | `( R: x -- x x )` | C | Copy the top of the return stack onto it (the opcode RDUP). |
| `READ-FILE` | `( a u fileid -- u2 ior )` | F | up to u bytes to a, u2 there were |
| `READ-LINE` | `( a u fileid -- u2 f ior )` | F | a line of up to u characters, without its end (LF or CR LF); f FALSE: the file's end |
| `RECEIVE` | `( u -- )` |  | Receive an image over the serial port; its payload goes into blocks u, u+1, ... |
| `RECEIVE-FILE` | `( u "path" -- )` | F | a file from the PC (an image of it, as RECEIVE) into blocks u, u + 1, ... (u 0: in DATA), and a new entry for it; kind and format by its extension |
| `RECEIVED` | `( -- a )` |  | Variable: the length in bytes of the last RECEIVE's payload (a multiple of 4: the image pads it). |
| `RECURSE` | `( -- )` | I C | Compile a call of the word being defined. |
| `RELEASE` | `( facility -- )` | F | free the facility, if the running task owns it |
| `RENAME-FILE` | `( a1 n1 a2 n2 -- ior )` | F | the entry of path 1 gets path 2 |
| `REPEAT` | `( -- )` | I C | Loop back to BEGIN. |
| `REPOSITION-FILE` | `( ud fileid -- ior )` | F | the next byte is byte ud |
| `RESIZE` | `( a u -- a' ior )` | F | the block of ALLOCATE at a with room for u bytes: in place when it can grow into the free block after it (or shrinks), else a new block a' with the data copied and a freed. ior 0, else -61 (a stays as it was) |
| `RESIZE-FILE` | `( ud fileid -- ior )` | F | the open file has ud bytes: cut, or 0 behind its end. Like WRITE-FILE it counts from CLOSE-FILE on |
| `RM` | `( "path" -- )` | F | an entry away: a file's (UNDELETE brings it back) or an empty directory's (not empty: -270); none: -266 |
| `RMDIR` | `( "path" -- )` | F | an empty directory away; not a directory: -266 |
| `RMTREE` | `( "path" -- )` | F | a directory away with all that is in it, at once and without asking; not a directory: -266. UNDELETE does not bring back what was in it |
| `ROT` | `( a b c -- b c a )` |  | Rotate the third item to the top. |
| `RROTATE` | `( x u -- x' )` |  | Rotate right by u bits (u mod 32). |
| `RSHIFT` | `( x u -- x' )` |  | Logical shift right by u bits (0s shifted in). |
| `RUN` | `( "path" -- )` | F | a program (kind 0 .. 2; else -272): source blocks are LOADed, a text file INCLUDED; a Scheme program (format 1) by the Scheme, which is loaded first when it is not there |
| `S"` | `( "ccc"" -- a n )` | I | A string; compiled into a definition, or into a buffer while interpreting: the last two are always there (of up to 341 characters each). Longer than 1024: THROW -18. |
| `S0` | `( -- a )` | F | User variable: PSP when the parameter stack is empty |
| `S>D` | `( n -- d )` |  | Sign-extend a single to a double. |
| `SAME-NAME?` | `( a1 n1 a2 n2 -- f )` | F | the two words are the same, small and capital letters alike |
| `SAVE-BUFFERS` | `( -- )` |  | Write the changed buffers to the card. |
| `SAVE-FILE` | `( a u "path" -- )` | F | u bytes from a as a file, in one go |
| `SCR` | `( -- a )` |  | Variable: the block LIST showed last (or NEW-SOURCE made). |
| `SCREEN` | `( -- a )` | F | Facility: the screen (the task that owns it, 0: free; GET, RELEASE) |
| `SEARCH-WORDLIST` | `( a n wid -- 0 \| xt 1 \| xt -1 )` | F | the word a n in word list wid only: 1 immediate, -1 not |
| `SERIAL` | `( -- a )` | F | Facility: the serial port's output |
| `SERIAL-GET` | `( u xt -- ior )` | F | u bytes from the PC, fast (tools/put.py): xt ( a n -- ) takes each piece of up to 128 KB; it prints nothing. ior -285: the PC does not send, -59: no room, else what xt threw |
| `SET-CURRENT` | `( wid -- )` | F | new definitions go into the word list wid |
| `SET-RANGE` | `( u n "name" -- )` |  | Add or change a range of the volume. |
| `SET-SIZE` | `( w h "path" -- )` | F | a file's two cells for its kind: a picture's width, height (SHOW); a sound's rate, channels (2 stereo) |
| `SHADOW` | `( u -- )` |  | Block u documents block SCR (0: none). |
| `SHOW` | `( "path" -- )` | F | a picture at the top left corner, where the screen shows graphics (GRAPHIC); its colours go into the palette (0 256 PAL-START: the start's again). PIX, the flo32's own format: 1,024 bytes of PALETTE, then width x height pixels, a byte each (SET-SIZE), cut at 640 x 480. BMP: 1 to 32 bits a pixel, not packed; PNG: all kinds; JPEG: most. A larger one is made smaller to fit |
| `SIGN` | `( n -- )` |  | Add a '-' if n is negative. |
| `SLEEP` | `( task -- )` |  | Put a task to sleep, until WAKE; a wait in MS is over then. |
| `SM/REM` | `( d n -- rem quot )` |  | Signed divide, symmetric (rounded toward 0). |
| `SOURCE` | `( -- a n )` |  | The current input: address and length. |
| `SOURCE-BLOCK?` | `( a -- f )` | F | the block (its buffer a) is a source block |
| `SOURCE-OF` | `( xt -- u )` | F | the source block the word xt was LOADed from (0: none: a word of the kernel, of a text file, or typed) |
| `SPACE` | `( -- )` |  | Output a space. |
| `SPACES` | `( n -- )` |  | Output n spaces. |
| `STARTUP` | `( u -- )` |  | COLD loads block u at start (0: none). |
| `STATE` | `( -- a )` |  | User variable: 0 interpreting, -1 compiling. |
| `STATUS` | `( -- a )` | F | User variable: 1 the task is awake, 0 asleep (WAKE, SLEEP, STOP) |
| `STOP` | `( -- )` |  | Put the running task to sleep and PAUSE; it runs again after WAKE. |
| `SWAP` | `( a b -- b a )` |  | Exchange the top two items. |
| `SYSTEM` | `( -- )` | F | the word list SYSTEM (the system's variables) in place of the first of the search order |
| `SYSTEM-WORDLIST` | `( -- wid )` |  | The word list SYSTEM: the system's variables (CONTEXT, #ORDER, CURRENT, VOC-LINK). |
| `TASK` | `( "name" -- )` | F | a background task: its user area, HOLD and PAD (128 bytes each, for number output), its stacks; in the ring, asleep. name gives its UP |
| `TASK-NAME` | `( task -- a n )` | F | the task's name: of TASK name (NAME), OPERATOR's |
| `TERMINAL` | `( "name" -- )` | F | a task that can run the interpreter: as TASK, with a TIB, WORD's buffer, HOLD and PAD of 256 bytes each |
| `THEN` | `( -- )` | I C | End an IF. |
| `THROW` | `( n -- )` |  | 0: nothing; else return to the innermost CATCH with n (no CATCH: the message and QUIT). |
| `THRU` | `( u1 u2 -- )` |  | LOAD blocks u1 to u2. |
| `TITLE` | `( addr n -- )` |  | Set the title of block SCR (32 characters at most). |
| `TO` | `( x "name" -- )` | F | the VALUE name is x from now on (compiled: when the word runs) |
| `TRUE` | `( -- -1 )` |  | The true flag. |
| `TUCK` | `( a b -- b a b )` |  | Copy the top item below the second. |
| `TYPE` | `( a n -- )` |  | Output a string. |
| `TYPE-INDEX` | `( from to n -- )` | F | a line for each source block from .. to of type n: its number, when it was last written, its title |
| `U!` | `( x task off -- )` | F | x into the cell at UP + off of the task |
| `U.` | `( u -- )` |  | Print an unsigned number and a space. |
| `U.R` | `( u w -- )` |  | Print an unsigned number right-aligned in w columns. |
| `U<` | `( u1 u2 -- f )` |  | True if u1 < u2 (unsigned). |
| `U<=` | `( u1 u2 -- f )` |  | True if u1 <= u2 (unsigned). |
| `U>` | `( u1 u2 -- f )` |  | True if u1 > u2 (unsigned). |
| `U>=` | `( u1 u2 -- f )` |  | True if u1 >= u2 (unsigned). |
| `UM*` | `( u1 u2 -- ud )` |  | Unsigned 32 x 32 multiply, 64-bit result. |
| `UM+` | `( u1 u2 -- u carry )` |  | Add; carry is 1 if the sum overflowed 32 bits, else 0. |
| `UM/MOD` | `( ud u -- urem uquot )` |  | Unsigned divide of a double by a single. |
| `UMAX` | `( u1 u2 -- u )` |  | The larger (unsigned). |
| `UMIN` | `( u1 u2 -- u )` |  | The smaller (unsigned). |
| `UNDELETE` | `( "path" -- )` | F | the last file deleted under that path, or that SAVE-FILE and the like replaced, back again: possible until |
| `UNLOOP` | `( -- )` | C | Drop the loop parameters (before EXIT inside a DO loop). |
| `UNTIL` | `( f -- )` | I C | Loop back to BEGIN until f is true. |
| `UNUSED` | `( -- u )` |  | Bytes left in the dictionary. |
| `UNZIP` | `( "path" -- )` | F | a ZIP archive unpacked, with its directories, into a directory with its name (without .zip) in the current one. Files that are there already stay |
| `UP@` | `( -- task )` |  | The running task: its UP, the address of its user area + $80 (tasks.md). |
| `UPDATE` | `( -- )` |  | Mark the last BLOCK / BUFFER as changed. |
| `USER` | `( "name" -- )` | F | a new user variable: the next free cell of every task's user area (up to 83 of them; ABORT" when it is full) |
| `VALUE` | `( x "name" -- )` | F | name gives x; x TO name changes it |
| `VARIABLE` | `( "name" -- )` |  | Make a variable (one cell, inlined when used). |
| `VOCABULARY` | `( "name" -- )` | F | a vocabulary: name puts its word list in place of the first of the search order |
| `VOLUME` | `( -- )` |  | Print the volume: its name, the startup block, the ranges. |
| `W/O` | `( -- fam )` | F | OPEN-FILE: only to write |
| `WAKE` | `( task -- )` |  | Wake a task (it runs at its next turn). |
| `WARM` | `( -- )` | F | everything back in order, as COLD leaves it, but nothing defined is lost: the words, the variables, the FORTH heap, a loaded Scheme, the changed blocks in their buffers all stay. The other tasks HALTed (ACTIVATE starts them again), the facilities and the GUI's mark free, the sound, the sprites, the mouse and timer 1 off, the text on the whole screen, cleared, green on black, 'KEY and 'EMIT, the keys' repeat and the break key as at COLD, DECIMAL, ONLY FORTH DEFINITIONS; the stacks empty, QUIT. The palette, the fonts and the pixels stay as they are. Only for OPERATOR |
| `WHEEL-DIV` | `( -- a )` | F | Variable: WHEEL-KEY: so many clicks of the wheel are a step (2; with 1 each of them is) |
| `WHEEL-KEY` | `( -- x )` | F | a step of the wheel as K-WHEEL-UP or K-WHEEL-DOWN (0: none). The first click after a rest, or the other way, is one; then every WHEEL-DIV-th: a mouse that sends two clicks for a notch, or a quick turn, does not jump |
| `WHEEL-LAST` | `( -- a )` | F | Variable: WHEEL-KEY: when the last click was (MILLIS), its way (1, -1), how many came since a step at once |
| `WHEEL-REST` | `( -- a )` | F | Variable: WHEEL-KEY: a click so many milliseconds after the last one is a step at once (200) |
| `WHILE` | `( f -- )` | I C | In BEGIN ... WHILE ... REPEAT: leave the loop when f is false. |
| `WITHIN` | `( x lo hi -- f )` |  | True if lo <= x < hi (computed as x-lo U< hi-lo, so it also works for unsigned ranges and ranges that wrap). |
| `WORD` | `( c "ccc<c>" -- c-addr )` |  | Parse up to c, skipping leading c's; a counted string in the WORD buffer. |
| `WORDLIST` | `( -- wid )` | F | a new word list, empty |
| `WRITE-FILE` | `( a u fileid -- ior )` | F | u bytes from a into the file |
| `WRITE-LINE` | `( a u fileid -- ior )` | F | u characters and a LF |
| `XOR` | `( x1 x2 -- x3 )` |  | Bitwise exclusive or. |
| `ZIP-LS` | `( "path" -- )` | F | what is in a ZIP archive: the bytes of each |
| `[` | `( -- )` | I | Switch to interpreting. |
| `[']` | `( "name" -- )` | I C | Compile the xt of name as a literal. |
| `[ASM` | `( -- )` | F | in a colon definition: flo32 code up to ASM] (interpreting, ASSEMBLER first in the search order) |
| `[CHAR]` | `( "c" -- )` | I C | Compile a character as a literal. |
| `[DEFINED]` | `( "name" -- f )` | F | name is found in the search order |
| `[ELSE]` | `( -- )` | F | the end of [IF]'s true part: the text skipped up to its [THEN] |
| `[IF]` | `( f -- )` | F | false: the text skipped up to its [ELSE] (then interpreted from there) or its [THEN]; true: the text interpreted (an [ELSE] then skips to the [THEN]) |
| `[THEN]` | `( -- )` | F | the end of the [IF]: nothing to do |
| `[UNDEFINED]` | `( "name" -- f )` | F | name is not found in the search order |
| `\S` | `( -- )` |  | Skip the rest of the block being LOADed (at the prompt: of the line); LOAD goes on with the block it CHAINs to. |
| `\\S` | `( -- )` |  | Skip the rest of the block being LOADed and end its chain: LOAD follows no CHAIN (BLK 0); an outer LOAD or THRU goes on. |
| `]` | `( -- )` |  | Switch to compiling. |

## ASSEMBLER

317 words.

| word | stack | flags | description |
|---|---|---|---|
| `(BR)` | `( cond a n -- )` | F | CBR (n 3) or CBRL (n 4) to a |
| `(JUMP)` | `( a op n -- )` | F | a call or a jump of n bytes (opcode op) to a |
| `(LOCAL)` | `( x a op -- )` | F | an instruction with a target in its own line (CJMPL, UNEXT): byte 1 = x << 4 + a's offset in the line |
| `(SHORT)` | `( a op -- )` | F | JSRS / JSR / JSRL (op $42), or JMPS / JMP / JMPL (op $43): the shortest that reaches a |
| `>B` | `( x b -- x' )` | F | the byte b below the bytes x |
| `?FITS` | `( n bits -- n )` | F | n, or the error "asm: out of reach" when it does not fit |
| `?ONE-S3` | `( x1 x2 -- x1 x2 )` | F | at most one of the two registers of stage 3 |
| `A` | `( -- cond )` | F | the condition 14: always |
| `ABS,` | `( dst src -- )` | F | ABS ($89): dst = \|src\| |
| `ADC,` | `( -- )` | F | ADC ($11): T = S + T + C, pop into S |
| `ADC2,` | `( dst src -- )` | F | ADC2 ($91): dst = dst + C + src |
| `ADC3,` | `( dst src1 src2 -- )` | F | ADC3 ($D1): dst = src1 + C + src2 |
| `ADCR,` | `( dst src -- )` | F | ADCR ($51): dst = dst + src + C; one of them T |
| `ADD,` | `( -- )` | F | ADD ($10): T = S + T, pop into S |
| `ADD2,` | `( dst src -- )` | F | ADD2 ($90): dst = dst + src |
| `ADD3,` | `( dst src1 src2 -- )` | F | ADD3 ($D0): dst = src1 + src2 |
| `ADDI2,` | `( reg n -- )` | F | ADDI2 ($8A): reg = reg + n (-128 .. 127; not PC) |
| `ADDR,` | `( dst src -- )` | F | ADDR ($50): dst = dst + src; one of them T |
| `AGAIN,` | `( a -- )` | F | back to a (a jump) |
| `AHEAD,` | `( -- a )` | F | a jump forward, to THEN, (CBRL A) |
| `ALU2:` | `( op "name" -- )` | F | dst = dst op src ($90 .. $97) named name: ( dst src -- ), at most one register of stage 3 |
| `ALU3:` | `( op "name" -- )` | F | dst = src1 op src2 ($D0 .. $D7) named name: ( dst src1 src2 -- ), at most one source of stage 3 |
| `AND,` | `( -- )` | F | AND ($18): T = S & T, pop into S |
| `AND2,` | `( dst src -- )` | F | AND2 ($94): dst = dst & src |
| `AND3,` | `( dst src1 src2 -- )` | F | AND3 ($D4): dst = src1 & src2 |
| `ANDR,` | `( dst src -- )` | F | ANDR ($54): dst = dst & src; one of them T |
| `AREG` | `( x -- sel )` | F | an address register of LDR, STR: r0 .. r31, T, S, R, L, PC, PSP, RSP, FP |
| `ASL,` | `( -- )` | F | ASL ($20): T << 1, bit 31 kept |
| `ASM]` | `( -- )` | F | the end of [ASM: back to compiling, ASSEMBLER out of the search order |
| `ASR,` | `( -- )` | F | ASR ($21): T >> 1, the sign kept |
| `ASR2,` | `( dst src -- )` | F | ASR2 ($9A): dst = dst >> (the sign kept) src[4:0] |
| `ASR3,` | `( dst src1 src2 -- )` | F | ASR3 ($DA): dst = src1 >> (the sign kept) src2[4:0] |
| `ASRI,` | `( n -- )` | F | ASRI ($47): T = T >> n, the sign kept (n 0 .. 31) |
| `AT` | `( n -- a )` | F | where a branch of n bytes would start (after ROOM's padding) |
| `B,` | `( x -- )` | F | the low byte of x at HERE |
| `BEGIN,` | `( -- a )` | F | where UNTIL, AGAIN, REPEAT, go back to |
| `BR,` | `( cond a -- )` | F | CBR, or CBRL, when CBR, does not reach |
| `CALL,` | `( a -- )` | F | a call of a, the shortest that reaches (a word: ' name CALL,) |
| `CAR,` | `( -- )` | F | CAR ($2C): T = the word at T - 1 |
| `CBR,` | `( cond a -- )` | F | CBR ($81): to a if the condition holds (-2048 .. 2047) |
| `CBRL,` | `( cond a -- )` | F | CBRL ($C1): to a if the condition holds (+-512 KB) |
| `CC` | `( -- cond )` | F | the condition 3: C = 0 |
| `CDR,` | `( -- )` | F | CDR ($2D): T = the word at T + 3 |
| `CJMPL,` | `( cond a -- )` | F | CJMPL ($41): to a, in the same line, if the condition holds |
| `CLRC,` | `( -- )` | F | CLRC ($7F $00): C = 0 |
| `CLRE,` | `( -- )` | F | CLRE ($7F $08): E = 0 |
| `CLRN,` | `( -- )` | F | CLRN ($7F $04): N = 0 |
| `CLRV,` | `( -- )` | F | CLRV ($7F $06): V = 0 |
| `CLRZ,` | `( -- )` | F | CLRZ ($7F $02): Z = 0 |
| `CLZ,` | `( dst src -- )` | F | CLZ ($89): dst = the leading 0 bits of src |
| `CMP,` | `( -- )` | F | CMP ($1E): the flags of S - T |
| `CMP2,` | `( dst src -- )` | F | CMP2 ($97): the flags of dst - src, nothing written |
| `CMP3,` | `( dst src1 src2 -- )` | F | CMP3 ($D7): the flags of src1 - src2, and dst = them (bits 3..0 V N Z C) |
| `CMPI2,` | `( reg n -- )` | F | CMPI2 ($8A): the flags of reg - n (-128 .. 127; not PC) |
| `CMPR,` | `( dst src -- )` | F | CMPR ($57): the flags of dst - src, nothing written; one of them T |
| `CODE-CELL` | `( -- a )` | F | the header cell of the word CODE is making |
| `CODE-DEPTH` | `( -- a )` | F | the stack's depth at CODE: END-CODE checks it |
| `CODE-XT` | `( -- a )` | F | the xt of the word CODE is making |
| `COND` | `( c -- c )` | F | a condition, 0 .. 15 |
| `CONS,` | `( -- )` | F | CONS ($31): ( car cdr -- cell ) a cell at L |
| `CS` | `( -- cond )` | F | the condition 2: C = 1 |
| `CSUB,` | `( -- )` | F | CSUB ($14): T = T - S if no borrow |
| `CUT` | `( x -- x n )` | F | how many bytes of the instruction x go to HERE: its length; fewer, up to the line's end, when the others are all 0 (fetch reads them as 0 and goes on at the next line: the line rule); 0 when it does not fit here |
| `DEC,` | `( -- )` | F | DEC ($29): T = T - 1 |
| `DECR,` | `( reg -- )` | F | DECR ($44): reg = reg - 1 |
| `DECW,` | `( -- )` | F | DECW ($2B): T = T - 4 |
| `DECWR,` | `( reg -- )` | F | DECWR ($44): reg = reg - 4 |
| `DIP,` | `( -- )` | F | DIP ($06): push S; S and T stay |
| `DIVS,` | `( -- )` | F | DIVS ($15): one step of a 64 / 32 division |
| `DRIP,` | `( -- )` | F | DRIP ($09): pop into T; S stays |
| `DROP,` | `( -- )` | F | DROP ($03): T = S, pop into S |
| `DROT,` | `( -- )` | F | DROT ($0F): ( a b c -- c a b ) |
| `DUP,` | `( -- )` | F | DUP ($02): push S, S = T |
| `ELSE,` | `( a1 -- a2 )` | F | the IF, at a1 goes here, after a jump over the part to THEN, |
| `END-CODE` | `( -- )` | F | the end of CODE: the word can be found now (it is not changed: end it with RET, or a jump) |
| `END-INLINE` | `( -- )` | F | END-CODE with a RET, after the code, and the word inlined: a caller gets a copy of its code (1 .. 15 bytes, no calls and no branches out of it) |
| `ENTER,` | `( u -- )` | F | ENTER ($46): a frame of u words (0 .. 255) on the return stack |
| `ENTER2,` | `( u -- )` | F | ENTER2 ($86): a frame of u words (0 .. 65535) |
| `ENTER3,` | `( u -- )` | F | ENTER3 ($C6): a frame of u words (0 .. $FFFFFF) |
| `EQ` | `( -- cond )` | F | the condition 0: Z = 1 (equal) |
| `EXC,` | `( u -- )` | F | EXC ($4A): exception u (0 .. 255), through VEC + 4u |
| `EXEC,` | `( -- )` | F | EXEC ($1F): exchange R and PC |
| `EXT:` | `( b1 "name" -- )` | F | an EXT instruction ($7F) with byte 1 b1 named name |
| `FITS?` | `( n bits -- f )` | F | n fits in a signed field of that many bits |
| `FP` | `( -- reg )` | F | register FP, the frame pointer (stage 3) |
| `FR2:` | `( op "name" -- )` | F | a shift or MIN / MAX of two registers ($98 .. $A3) named name: ( dst src -- ), r0 .. r31, T, S, R, L |
| `FR3:` | `( op "name" -- )` | F | the word name, a shift or MIN / MAX of three registers ($D8 .. $E3): ( dst src1 src2 -- ), r0 .. r31, T, S, R, L |
| `FREG` | `( x -- sel )` | F | a register of the register file: r0 .. r31, T, S, R, L |
| `GE` | `( -- cond )` | F | the condition 10: N = V (signed >=) |
| `GOTO,` | `( a -- )` | F | a jump to a, the shortest that reaches |
| `GT` | `( -- cond )` | F | the condition 12: Z = 0 and N = V (signed >) |
| `HI` | `( -- cond )` | F | the condition 8: C = 1 and Z = 0: higher (unsigned >) |
| `HLIM` | `( -- reg )` | F | register HLIM, the heap limit of CONS (stage 3) |
| `HS` | `( -- cond )` | F | the condition 2: C = 1: higher or same (unsigned >=) |
| `IF,` | `( cond -- a )` | F | the part up to ELSE, or THEN, runs when the condition holds (a CBRL with the opposite condition) |
| `ILEN` | `( x -- n )` | F | the length of the instruction x, 1 .. 4 (bits 7..6 of its opcode) |
| `IMM3` | `( -- a )` | F | LD3:'s byte 2 bit 6: $40 the offset a constant, 0 a register |
| `IMM8` | `( n -- b )` | F | a signed 8-bit constant (-128 .. 127) as a byte |
| `INC,` | `( -- )` | F | INC ($28): T = T + 1 |
| `INCR,` | `( reg -- )` | F | INCR ($44): reg = reg + 1 |
| `INCW,` | `( -- )` | F | INCW ($2A): T = T + 4 |
| `INCWR,` | `( reg -- )` | F | INCWR ($44): reg = reg + 4 |
| `INS,` | `( x -- )` | F | the instruction x at HERE, whichever it is (bytes above its length do not matter): cut off at the line's end, or LINE, first, when it does not fit |
| `INTR,` | `( u -- )` | F | INTR ($49): interrupt u (0 .. 255), through VEC + 4u |
| `INV,` | `( -- )` | F | INV ($1B): T = ~T |
| `IPSP` | `( -- reg )` | F | register iPSP, the interrupts' PSP (stage 3) |
| `IPSPH` | `( -- reg )` | F | register iPSPH (stage 3) |
| `IPSPL` | `( -- reg )` | F | register iPSPL (stage 3) |
| `IRSP` | `( -- reg )` | F | register iRSP, the interrupts' RSP (stage 3) |
| `IRSPH` | `( -- reg )` | F | register iRSPH (stage 3) |
| `IRSPL` | `( -- reg )` | F | register iRSPL (stage 3) |
| `JMP,` | `( a -- )` | F | JMP ($83): a jump to a (+-32 KB) |
| `JMPL,` | `( a -- )` | F | JMPL ($C3): a jump to a (+-8 MB) |
| `JMPS,` | `( a -- )` | F | JMPS ($43): a jump to a (-128 .. 127) |
| `JSR,` | `( a -- )` | F | JSR ($82): a call of a (+-32 KB) |
| `JSRL,` | `( a -- )` | F | JSRL ($C2): a call of a (+-8 MB) |
| `JSRS,` | `( a -- )` | F | JSRS ($42): a call of a (-128 .. 127 from the next instruction) |
| `L` | `( -- reg )` | F | register L, the Lisp heap pointer |
| `LD3:` | `( op size sign "name" -- )` | F | LDR3, STR3 ($C4, $C5) named name: ( data base off -- ), off a register or a constant -128 .. 127 |
| `LD:` | `( op size sign "name" -- )` | F | LDR, STR ($84, $85) named name: ( data addr -- ) |
| `LDA,` | `( reg x -- )` | F | reg (r0 .. r31) = x, any 32-bit value: MOVI2, or else DUP, LIT, MOVR, DROP,: T and the stacks are as they were |
| `LDR,` | `( data addr -- )` | F | LDR ($84): data = the word at addr |
| `LDR3,` | `( data base off -- )` | F | LDR3 ($C4): data = the word at base + off |
| `LDRB,` | `( data addr -- )` | F | LDRB ($84): data = the byte at addr |
| `LDRB3,` | `( data base off -- )` | F | LDRB3 ($C4): data = the byte at base + off |
| `LDRH,` | `( data addr -- )` | F | LDRH ($84): data = the halfword at addr |
| `LDRH3,` | `( data base off -- )` | F | LDRH3 ($C4): data = the halfword at base + off |
| `LDRSB,` | `( data addr -- )` | F | LDRSB ($84): data = the byte at addr, sign-extended |
| `LDRSB3,` | `( data base off -- )` | F | LDRSB3 ($C4): data = the byte at base + off, sign-extended |
| `LDRSH,` | `( data addr -- )` | F | LDRSH ($84): data = the halfword at addr, sign-extended |
| `LDRSH3,` | `( data base off -- )` | F | LDRSH3 ($C4): data = the halfword at base + off, sign-extended |
| `LE` | `( -- cond )` | F | the condition 13: Z = 1 or N <> V (signed <=) |
| `LE,` | `( x n -- )` | F | the n low bytes of x at HERE, the lowest first (little-endian) |
| `LEAVE,` | `( -- )` | F | LEAVE ($30): RSP = FP, pop FP (drops ENTER's frame) |
| `LINE,` | `( -- )` | F | a SKIP ($3C) and 0s up to the start of the next line (nothing at a line's start): fetch goes on at the next line, 1 tick however long the padding |
| `LIT,` | `( x -- )` | F | T = x, the shortest way: LIT8, LIT16, LIT24, or LIT24 and LITH (T replaced: DUP, first to push) |
| `LIT16,` | `( n -- )` | F | LIT16 ($80): T = n, -32768 .. 32767 |
| `LIT24,` | `( n -- )` | F | LIT24 ($C0): T = n, a signed 24-bit constant |
| `LIT8,` | `( n -- )` | F | LIT8 ($40): T = n, -128 .. 127 (T replaced: DUP, first to push) |
| `LITH,` | `( u -- )` | F | LITH ($45): T bits 31..24 = u (0 .. 255), the rest of T stays |
| `LO` | `( -- cond )` | F | the condition 3: C = 0: lower (unsigned <) |
| `LPOP,` | `( -- )` | F | LPOP ($35): DUP, then pop the Lisp stack into T |
| `LPUSH,` | `( -- )` | F | LPUSH ($34): push T onto the Lisp stack, then DROP |
| `LS` | `( -- cond )` | F | the condition 9: C = 0 or Z = 1: lower or same (unsigned <=) |
| `LSL,` | `( -- )` | F | LSL ($22): T << 1 |
| `LSL2,` | `( dst src -- )` | F | LSL2 ($98): dst = dst << src[4:0] |
| `LSL3,` | `( dst src1 src2 -- )` | F | LSL3 ($D8): dst = src1 << src2[4:0] |
| `LSLI,` | `( n -- )` | F | LSLI ($47): T = T << n (n 0 .. 31) |
| `LSP` | `( -- reg )` | F | register LSP, the Lisp stack pointer (stage 3) |
| `LSPH` | `( -- reg )` | F | register LSPH, the Lisp stack's highest (stage 3) |
| `LSPL` | `( -- reg )` | F | register LSPL, the Lisp stack's lowest (stage 3) |
| `LSR,` | `( -- )` | F | LSR ($23): T >> 1, 0 in |
| `LSR2,` | `( dst src -- )` | F | LSR2 ($99): dst = dst >> (0s in) src[4:0] |
| `LSR3,` | `( dst src1 src2 -- )` | F | LSR3 ($D9): dst = src1 >> (0s in) src2[4:0] |
| `LSRI,` | `( n -- )` | F | LSRI ($47): T = T >> n, 0s in (n 0 .. 31) |
| `LT` | `( -- cond )` | F | the condition 11: N <> V (signed <) |
| `MAX2,` | `( dst src -- )` | F | MAX2 ($A1): dst = the larger, signed of dst, src |
| `MAX3,` | `( dst src1 src2 -- )` | F | MAX3 ($E1): dst = the larger, signed of src1, src2 |
| `MAXU2,` | `( dst src -- )` | F | MAXU2 ($A3): dst = the larger, unsigned of dst, src |
| `MAXU3,` | `( dst src1 src2 -- )` | F | MAXU3 ($E3): dst = the larger, unsigned of src1, src2 |
| `MI` | `( -- cond )` | F | the condition 4: N = 1 |
| `MIN2,` | `( dst src -- )` | F | MIN2 ($A0): dst = the smaller, signed of dst, src |
| `MIN3,` | `( dst src1 src2 -- )` | F | MIN3 ($E0): dst = the smaller, signed of src1, src2 |
| `MINU2,` | `( dst src -- )` | F | MINU2 ($A2): dst = the smaller, unsigned of dst, src |
| `MINU3,` | `( dst src1 src2 -- )` | F | MINU3 ($E2): dst = the smaller, unsigned of src1, src2 |
| `MOV2,` | `( dst src -- )` | F | MOV2 ($8C): dst = src, any two registers |
| `MOVI2,` | `( dst n -- )` | F | MOVI2 ($8C): dst = n (-128 .. 127) |
| `MOVR,` | `( dst src -- )` | F | MOVR ($4C): dst = src; one of them T |
| `MUL,` | `( -- )` | F | MUL ($16): {S, T} = S * T, unsigned |
| `MULS,` | `( -- )` | F | MULS ($1D): one step of a 32 x 32 multiply |
| `NE` | `( -- cond )` | F | the condition 1: Z = 0 (not equal) |
| `NEG,` | `( -- )` | F | NEG ($1C): T = 0 - T |
| `NEXT,` | `( reg a -- )` | F | NEXT2, or NEXT3, when NEXT2, does not reach |
| `NEXT2,` | `( reg a -- )` | F | NEXT2 ($88): reg <> 0: reg = reg - 1, to a (-128 .. 127); else for R drop R |
| `NEXT3,` | `( reg a -- )` | F | NEXT3 ($C8): NEXT2, with a 16-bit offset |
| `NIP,` | `( -- )` | F | NIP ($07): pop into S; T stays |
| `NOP,` | `( -- )` | F | NOP ($00): no operation |
| `NOT-COND` | `( c -- c' )` | F | the opposite condition (EQ NE, CS CC, ...; A and TZ have none) |
| `OFF3` | `( -- a )` | F | LD3:'s offset: a register's selector or the 8-bit constant |
| `OFFSET` | `( off -- )` | F | the offset of LDR3, STR3 into OFF3, IMM3: a register (not PC) or a constant -128 .. 127 |
| `OP1` | `( b0 -- )` | F | a 1-byte instruction |
| `OP1:` | `( b0 "name" -- )` | F | an instruction of one byte b0 named name |
| `OP2` | `( b1 b0 -- )` | F | a 2-byte instruction, b0 its opcode byte |
| `OP3` | `( b2 b1 b0 -- )` | F | a 3-byte instruction |
| `OP4` | `( b3 b2 b1 b0 -- )` | F | a 4-byte instruction |
| `OR,` | `( -- )` | F | OR ($19): T = S \| T, pop into S |
| `OR2,` | `( dst src -- )` | F | OR2 ($95): dst = dst \| src |
| `OR3,` | `( dst src1 src2 -- )` | F | OR3 ($D5): dst = src1 \| src2 |
| `ORR,` | `( dst src -- )` | F | ORR ($55): dst = dst \| src; one of them T |
| `OVER,` | `( -- )` | F | OVER ($05): push S, exchange S and T |
| `PC` | `( -- reg )` | F | register PC: as a source the next instruction's address, as a destination a jump |
| `PCNT,` | `( dst src -- )` | F | PCNT ($89): dst = the 1 bits of src |
| `PL` | `( -- cond )` | F | the condition 5: N = 0 |
| `POP,` | `( -- )` | F | POP ($0B): T = R, pop into R |
| `POPF,` | `( -- )` | F | POPF ($39): ST = R (the flags, E), pop into R |
| `POPS,` | `( -- )` | F | POPS ($0D): S = R, pop into R |
| `PSP` | `( -- reg )` | F | register PSP, the parameter stack pointer (stage 3) |
| `PSPH` | `( -- reg )` | F | register PSPH, PSP's highest (stage 3) |
| `PSPL` | `( -- reg )` | F | register PSPL, PSP's lowest (stage 3) |
| `PUSH,` | `( -- )` | F | PUSH ($0A): push R, R = T |
| `PUSHF,` | `( -- )` | F | PUSHF ($38): push R, R = ST |
| `PUSHS,` | `( -- )` | F | PUSHS ($0C): push R, R = S |
| `R` | `( -- reg )` | F | register R, the top of the return stack |
| `R0` | `( -- reg )` | F | register r0 |
| `R1` | `( -- reg )` | F | register r1 |
| `R10` | `( -- reg )` | F | register r10 |
| `R11` | `( -- reg )` | F | register r11 |
| `R12` | `( -- reg )` | F | register r12 |
| `R13` | `( -- reg )` | F | register r13 |
| `R14` | `( -- reg )` | F | register r14 |
| `R15` | `( -- reg )` | F | register r15 |
| `R16` | `( -- reg )` | F | register r16 |
| `R17` | `( -- reg )` | F | register r17 |
| `R18` | `( -- reg )` | F | register r18 |
| `R19` | `( -- reg )` | F | register r19 |
| `R2` | `( -- reg )` | F | register r2 |
| `R20` | `( -- reg )` | F | register r20 |
| `R21` | `( -- reg )` | F | register r21 |
| `R22` | `( -- reg )` | F | register r22 |
| `R23` | `( -- reg )` | F | register r23 |
| `R24` | `( -- reg )` | F | register r24 |
| `R25` | `( -- reg )` | F | register r25 |
| `R26` | `( -- reg )` | F | register r26 |
| `R27` | `( -- reg )` | F | register r27 |
| `R28` | `( -- reg )` | F | register r28 |
| `R29` | `( -- reg )` | F | register r29 |
| `R3` | `( -- reg )` | F | register r3 |
| `R30` | `( -- reg )` | F | register r30 (GP: keep it) |
| `R31` | `( -- reg )` | F | register r31 (UP: keep it) |
| `R4` | `( -- reg )` | F | register r4 |
| `R5` | `( -- reg )` | F | register r5 |
| `R6` | `( -- reg )` | F | register r6 |
| `R7` | `( -- reg )` | F | register r7 |
| `R8` | `( -- reg )` | F | register r8 |
| `R9` | `( -- reg )` | F | register r9 |
| `RBIT,` | `( dst src -- )` | F | RBIT ($89): dst = src with its bits reversed |
| `RDROP,` | `( -- )` | F | RDROP ($3B): pop the return stack into R |
| `RDUP,` | `( -- )` | F | RDUP ($3A): push R; R stays |
| `REG` | `( x -- sel )` | F | the register's 6-bit selector (not a register: an error) |
| `REG:` | `( sel "name" -- )` | F | a register named name (a constant: sel + $100) |
| `REG?` | `( x -- f )` | F | x is a register (a selector + $100) |
| `REL` | `( a n -- off )` | F | the offset from the next instruction to a, for an instruction of n bytes laid down next |
| `REPEAT,` | `( a2 a1 -- )` | F | back to a1 (BEGIN,); the WHILE, at a2 comes out here |
| `RESOLVE` | `( a1 a2 -- )` | F | the CBRL at a1 goes to a2 |
| `RET,` | `( -- )` | F | RET ($01): PC = R, pop the return stack into R |
| `RM:` | `( op "name" -- )` | F | an instruction of T and a register (MOVR, ADDR, ...) named name: ( dst src -- ), one of them T |
| `ROL,` | `( -- )` | F | ROL ($24): T rotated left |
| `ROL2,` | `( dst src -- )` | F | ROL2 ($9B): dst = dst rotated left by src[4:0] |
| `ROL3,` | `( dst src1 src2 -- )` | F | ROL3 ($DB): dst = src1 rotated left by src2[4:0] |
| `ROLC,` | `( -- )` | F | ROLC ($26): T rotated left through C |
| `ROLI,` | `( n -- )` | F | ROLI ($47): T rotated left by n (n 0 .. 31) |
| `ROOM` | `( n -- )` | F | room for all n bytes of a branch or a call in this line, before its offset is worked out (REL): LINE, first if it would cross the line's end |
| `ROR,` | `( -- )` | F | ROR ($25): T rotated right |
| `ROR2,` | `( dst src -- )` | F | ROR2 ($9C): dst = dst rotated right by src[4:0] |
| `ROR3,` | `( dst src1 src2 -- )` | F | ROR3 ($DC): dst = src1 rotated right by src2[4:0] |
| `RORC,` | `( -- )` | F | RORC ($27): T rotated right through C |
| `RORI,` | `( n -- )` | F | RORI ($47): T rotated right by n (n 0 .. 31) |
| `ROT,` | `( -- )` | F | ROT ($0E): ( a b c -- b c a ) |
| `RPLACA,` | `( -- )` | F | RPLACA ($2E): the word at T - 1 = S |
| `RPLACD,` | `( -- )` | F | RPLACD ($2F): the word at T + 3 = S |
| `RSP` | `( -- reg )` | F | register RSP, the return stack pointer (stage 3) |
| `RSPH` | `( -- reg )` | F | register RSPH, RSP's highest (stage 3) |
| `RSPL` | `( -- reg )` | F | register RSPL, RSP's lowest (stage 3) |
| `RTI,` | `( -- )` | F | RTI ($36): return from an interrupt |
| `S` | `( -- reg )` | F | register S, the second of the parameter stack |
| `S3?` | `( sel -- f )` | F | a register of stage 3 (PSP, RSP, FP, TMPL, ST, ...: not the register file, not PC) |
| `SBC,` | `( -- )` | F | SBC ($13): T = S - T - (1 - C), pop into S |
| `SBC2,` | `( dst src -- )` | F | SBC2 ($93): dst = dst - borrow - src |
| `SBC3,` | `( dst src1 src2 -- )` | F | SBC3 ($D3): dst = src1 - borrow - src2 |
| `SBCR,` | `( dst src -- )` | F | SBCR ($53): dst = dst - src - (1 - C); one of them T |
| `SET,` | `( cond -- )` | F | SET ($4B): T = -1 if the condition holds, else 0 |
| `SET2,` | `( reg cond -- )` | F | SET2 ($8B): reg = -1 if the condition holds, else 0 |
| `SETB,` | `( cond -- )` | F | SETB ($4B): T = 1 if the condition holds, else 0 |
| `SETB2,` | `( reg cond -- )` | F | SETB2 ($8B): reg = 1 if the condition holds, else 0 |
| `SETC,` | `( -- )` | F | SETC ($7F $01): C = 1 |
| `SETE,` | `( -- )` | F | SETE ($7F $09): E = 1 |
| `SETN,` | `( -- )` | F | SETN ($7F $05): N = 1 |
| `SETV,` | `( -- )` | F | SETV ($7F $07): V = 1 |
| `SETZ,` | `( -- )` | F | SETZ ($7F $03): Z = 1 |
| `SHI:` | `( op "name" -- )` | F | a shift of T by a constant (SHI, $47) named name |
| `SKIP,` | `( -- )` | F | SKIP ($3C): go on at the start of the next line. What is laid down after it in this line is not run through, but a jump into it gets there (to start a loop at a line, for UNEXT, LINE, does it) |
| `SMUL,` | `( -- )` | F | SMUL ($17): {S, T} = S * T, signed |
| `ST` | `( -- reg )` | F | register ST, the status register: bits 3..0 V N Z C (stage 3) |
| `STEP:` | `( b1 "name" -- )` | F | INCR .. DECWR ($44) named name: ( reg -- ) |
| `STR,` | `( data addr -- )` | F | STR ($85): the word at addr = data |
| `STR3,` | `( data base off -- )` | F | STR3 ($C5): the word at base + off = data |
| `STRB,` | `( data addr -- )` | F | STRB ($85): the byte at addr = data |
| `STRB3,` | `( data base off -- )` | F | STRB3 ($C5): the byte at base + off = data |
| `STRH,` | `( data addr -- )` | F | STRH ($85): the halfword at addr = data |
| `STRH3,` | `( data base off -- )` | F | STRH3 ($C5): the halfword at base + off = data |
| `SUB,` | `( -- )` | F | SUB ($12): T = S - T, pop into S |
| `SUB2,` | `( dst src -- )` | F | SUB2 ($92): dst = dst - src |
| `SUB3,` | `( dst src1 src2 -- )` | F | SUB3 ($D2): dst = src1 - src2 |
| `SUBR,` | `( dst src -- )` | F | SUBR ($52): dst = dst - src; one of them T |
| `SWAP,` | `( -- )` | F | SWAP ($04): exchange S and T |
| `T` | `( -- reg )` | F | register T, the top of the parameter stack |
| `TADD,` | `( -- )` | F | TADD ($32): ADD, V also for a non-fixnum |
| `THEN,` | `( a -- )` | F | the IF, or ELSE, at a goes here |
| `TMPH` | `( -- reg )` | F | register TMPH (stage 3) |
| `TMPL` | `( -- reg )` | F | register TMPL (stage 3; MULS, DIVS) |
| `TSUB,` | `( -- )` | F | TSUB ($33): SUB, V also for a non-fixnum |
| `TTAG,` | `( mask value -- )` | F | TTAG ($87): Z = ((T & mask) = (value & mask)), the low 8 bits |
| `TUCK,` | `( -- )` | F | TUCK ($08): push T; S and T stay |
| `TZ` | `( -- cond )` | F | the condition 15: T (SET2: the register) is 0, whatever the flags |
| `U8` | `( u -- b )` | F | an unsigned 8-bit constant (0 .. 255) |
| `UN:` | `( opx "name" -- )` | F | ABS, CLZ, PCNT, RBIT ($89) named name: ( dst src -- ), r0 .. r31, T, S, R, L |
| `UNEXT,` | `( a -- )` | F | UNEXT ($48): R <> 0: R = R - 1, to a in the same line; else drop R |
| `UNTIL,` | `( a cond -- )` | F | back to a while the condition does not hold (out when it holds) |
| `VC` | `( -- cond )` | F | the condition 7: V = 0 |
| `VEC` | `( -- reg )` | F | register VEC, the vector table (stage 3) |
| `VS` | `( -- cond )` | F | the condition 6: V = 1 |
| `WAIT,` | `( -- )` | F | WAIT ($37): wait for a device's interrupt |
| `WHILE,` | `( a1 cond -- a2 a1 )` | F | on to the part up to REPEAT, while the condition holds |
| `XOR,` | `( -- )` | F | XOR ($1A): T = S ^ T, pop into S |
| `XOR2,` | `( dst src -- )` | F | XOR2 ($96): dst = dst ^ src |
| `XOR3,` | `( dst src1 src2 -- )` | F | XOR3 ($D6): dst = src1 ^ src2 |
| `XORR,` | `( dst src -- )` | F | XORR ($56): dst = dst ^ src; one of them T |

## COMPUTER

282 words.

| word | stack | flags | description |
|---|---|---|---|
| `(.DATE)` | `( day month year -- )` | F | a date: yyyy-mm-dd |
| `(ARROW)` | `( -- a )` | F | the arrow: 16 rows of two cells, the white pixels and the black edge, bit 15 the column 0 |
| `(BLIT)` | `( src dst w h sstride dstride op -- )` | F | wait for the blitter, then start operation op (0 FILL, 1 COPY, 2 COPY-KEY) with these registers; without a blitter the processor does it at once ((SOFT)) |
| `(BLIT-ROW)` | `( src dst w -- )` | F | copy one row; when its destination lies inside its source (dst - src below w), through BLIT-ROW |
| `(BLIT-UP)` | `( src dst w h sstride dstride -- )` | F | copy a row at a time, the last row first (h at least 1; each row through (BLIT-ROW)) |
| `(DATE!)` | `( day month year -- )` | F | set the date only (DATE! sets the DS3231 too); the time stays |
| `(EE-AT)` | `( ee -- )` | F | the EEPROM's address ee (0 .. 4095) to go on from (a START, the device, 2 bytes); ABORT when there is no EEPROM |
| `(EE-WAIT)` | `( -- )` | F | wait while the EEPROM writes (it does not answer then), 20 ms at most |
| `(EXT-CTRL)` | `( x mask k -- )` | F | the bits of mask in input k's 4 bits of CTRL to x's |
| `(HOUR>)` | `( x -- hour )` | F | the DS3231's hours register as 0 .. 23 (24-hour mode, or 12-hour with AM / PM) |
| `(HUES)` | `( -- a )` | F | the 16 pure hues of the start palette, a cell each, $00BBGGRR; then the 8 colours of LCARS |
| `(I2C)` | `( cmd -- status )` | F | a command to the I2C bus (CMD); waits until it is done |
| `(PERF%)` | `( n -- )` | F | counter n as a share of TICKS: "  12.3 %" |
| `(PERF.)` | `( n -- )` | F | counter n, right-aligned in 12 columns |
| `(PMASK)` | `( mask colour row p -- )` | F | the pixels of a row of pattern p in the colour: those whose bit is 1 in mask, bit 15 the column 0 |
| `(PROW)` | `( a n row p -- )` | F | a row of pattern p from the string a n: # white ($B0), + black ($0F), anything else left as it is |
| `(RTC-BUF!)` | `( sec min hour day month year -- )` | F | a time and a date into RTC-BUF, as the DS3231's registers 0 .. 6 (24-hour mode; the day of the week 1 Monday .. 7 Sunday; the years 2000 .. 2199) |
| `(S11)` | `( u -- n )` | F | the low 11 bits of u, signed |
| `(SND-STEREO)` | `( -- a )` | F | Variable: STEREO was on before SND-START (SND-STOP restores it) |
| `(SOFT)` | `( src dst w h sstride dstride op -- )` | F | the blitter's work done by the processor, a row at a time from the first (a computer built without it) |
| `(SOFT-ROW)` | `( src dst -- )` | F | one row of B-W bytes, as the blitter does it |
| `(SQW-WAIT)` | `( -- f )` | F | wait for the DS3231's next second (SQW falls), 1.25 s at most; false: no tick came (SQW not wired, or not a square wave) |
| `(TIME!)` | `( sec min hour -- )` | F | set the clock only (TIME! sets the DS3231 too); the second starts now |
| `(TINT)` | `( c v -- c' )` | F | a part c (0 .. 255) of a pure hue at the brightness v: up to 7 darker, from 8 on nearer to white; v < 0: -v eighths of it (LCARS) |
| `(UART1-HEAD)` | `( -- a )` | F | where the handler puts the next byte (S1VARS + 8) |
| `(UART1-Q)` | `( -- a )` | F | the receive queue: 1024 bytes in the system area (S1Q) |
| `(UART1-TAIL)` | `( -- a )` | F | where UART1-KEY takes the next byte (S1VARS + 12) |
| `-BLINK` | `( -- )` |  | What EMIT and T! write from now on does not blink. |
| `.00` | `( u -- )` | F | u in two decimal digits (with a leading 0) |
| `.0R` | `( u w -- )` | F | u in w decimal digits, with leading 0s |
| `.DATE` | `( -- )` | F | the date: yyyy-mm-dd |
| `.PERF` | `( -- )` | F | the counts, the waits as shares of the ticks, and the ticks a step |
| `.RTC` | `( -- )` | F | the DS3231's date, time and temperature: yyyy-mm-dd hh:mm:ss tt C |
| `.STAMP` | `( secs -- )` | F | a time stamp (the seconds since 2020-01-01): yyyy-mm-dd hh:mm:ss (19 characters) |
| `.TIME` | `( -- )` | F | the time of day: hh:mm:ss |
| `>BCD` | `( u -- x )` | F | a number 0 .. 99 as a BCD byte |
| `ALPHA!` | `( a n -- )` | F | the alpha of colour n: 0 transparent .. 255 solid; it counts for pixels with text behind them (LAYER 2 and 3) |
| `B-DS` | `( -- a )` | F | its destination stride |
| `B-OP` | `( -- a )` | F | its operation |
| `B-SS` | `( -- a )` | F | its source stride |
| `B-W` | `( -- a )` | F | the processor's blitter, without one: a row's width |
| `B-X` | `( -- a )` | F | the pattern of FILL (BFILL keeps it here too) |
| `BCD>` | `( x -- u )` | F | a BCD byte as a number (0 .. 99) |
| `BEEP` | `( -- )` | F | a short beep: 880 Hz, 100 ms (the program goes on) |
| `BFILL` | `( a w h stride x -- )` | F | start filling the rectangle at a with the 32-bit pattern x: byte k of every aligned word gets byte k of x (a colour c of the pixels: c $01010101 *; a text cell: the cell) |
| `BLINK` | `( -- )` |  | What EMIT and T! write from now on blinks (bit 15 of COLOURS). |
| `BLINK-RATE!` | `( n -- )` |  | Blinking characters are shown for n frames, then hidden for n (0 .. 63; 30 after the FPGA is loaded: once a second; 0: they do not blink, and the cursor stays inverted). |
| `BLINK-RATE@` | `( -- n )` |  | The frames blinking characters are shown, then hidden (see BLINK-RATE!). |
| `BLIT` | `( src dst w h sstride dstride -- )` | F | start copying the rectangle at src to dst. When dst lies above src and inside the source's bytes (scrolling down or right), it copies a row at a time from the last row (rows overlapping themselves through BLIT-ROW), and waits; give both the same stride then |
| `BLIT-IO` | `( -- a )` | F | the blitter: +0 SRC, +4 DST, +8 SIZE (w bits 9..0, h bits 25..16), +12 STRIDE (source 15..0, destination 31..16), +16 COLOUR, +20 CMD (0 FILL, 1 COPY, 2 COPY-KEY; +4 IE), +24 ACK; a read: STATUS (bit 0 BUSY, 1 DONE, 2 IE, 3 there) |
| `BLIT-KEY` | `( src dst w h sstride dstride -- )` | F | start copying the rectangle at src to dst, but not the bytes 0 of src: they are transparent (as a sprite's pixel 0). src and dst must not overlap |
| `BLIT-ROW` | `( -- a )` | F | where BLIT puts a row that overlaps itself: the region's last 1,040 bytes |
| `BLIT-WAIT` | `( -- )` | F | wait until the blitter has finished (PAUSE meanwhile) |
| `BLIT?` | `( -- f )` | F | the blitter is there (the computer may be built without it: BLIT=0) |
| `BOARD-IO` | `( -- a )` | F | the board: +4 BUTTONS (bit 0 S1, bit 1 S2), +8 TICKS, +12 CTRL (the buttons' interrupts) |
| `BREAK-MS` | `( -- a )` |  | Variable: the break key. A program has so many ms (250 at COLD) to read a Ctrl-C as a key; else it is stopped, THROW -28. 0: no break key. |
| `BUTTON?` | `( n -- f )` | F | button n (1 S1, 2 S2) pressed since the last BUTTON? n; S1 only after S1-BUTTON |
| `BUTTONS@` | `( -- x )` | F | the buttons as they are now: bit 0 S1, bit 1 S2 (1 pressed) |
| `CLG` | `( -- )` |  | Fill every pixel with the current paper colour. |
| `CLOCK` | `( -- a )` |  | Variable: the time of day, the seconds since midnight (0 .. 86399); 0 at COLD. |
| `CLOCK-JIFFY` | `( -- a )` |  | Variable: the clock's jiffies into the current second (0 .. VSYNC-RATE - 1); at VSYNC-RATE it is 0 again and CLOCK + 1. |
| `CLOCK-RTC` | `( -- a )` |  | Variable: 0, the clock counts a second each VSYNC-RATE jiffies; else the real-time clock's I2C bus (I2C-IO): a second at each tick of the DS3231's SQW (its interrupt, vector 31). RTC-LOAD sets it. |
| `CLS` | `( -- )` |  | Blank all 60 rows of text (a space in the current colours); the text window unscrolled, the cursor at its top. |
| `COLLISIONS` | `( -- ss sb )` | F | the sprites that touched another sprite (ss: bit n sprite n) and the background (sb: a graphics pixel not 0, or a character's ink) since the last COLLISIONS; a frame's findings come in once, after it is drawn |
| `COLOURS` | `( -- a )` |  | Variable: the colours EMIT and T! write in, the text cell's bytes 1 .. 3: the font + LAYER ($1000 .. $3000) + BLINK ($8000), the paper << 16, the ink << 24. |
| `CPU-HZ` | `( -- u )` | F | the processor's ticks a second (the timers' FREQ: 42,000,000) |
| `CRC32` | `( a n -- u )` |  | The CRC-32 of n bytes from a on (as zlib's). |
| `CRC32+` | `( u a n -- u' )` |  | The CRC-32 u of the bytes before goes on over n bytes from a on (u 0: the first ones). |
| `CYCLES` | `( -- u )` | F | the processor's ticks so far (the board's TICKS; round at 2^32: 102 s) |
| `DATE!` | `( day month year -- )` | F | set the date, and the DS3231's when there is one; the time stays |
| `DATE>DAYS` | `( day month year -- days )` | F | the days since 2020-01-01 of a date |
| `DATE@` | `( -- day month year )` | F | the date |
| `DAYS` | `( -- a )` |  | Variable: the date, the days since 2020-01-01 (0 at COLD); + 1 when CLOCK goes from 23:59:59 to 00:00:00. |
| `DAYS>DATE` | `( days -- day month year )` | F | a date of DAYS: the days since 2020-01-01 |
| `EE-ADDR` | `( -- dev )` | F | the I2C address of the module's AT24C32 EEPROM (A0 .. A2 open) |
| `EE-READ` | `( a n ee -- )` | F | n bytes (1 or more) of the EEPROM, from ee on, into a |
| `EE-WRITE` | `( a n ee -- )` | F | the n bytes at a into the EEPROM, from ee on: a page (32 bytes) at a time, each waited for |
| `EEC!` | `( c ee -- )` | F | byte ee (0 .. 4095) of the EEPROM; waits until it is written |
| `EEC@` | `( ee -- c )` | F | byte ee (0 .. 4095) of the EEPROM |
| `EXT-CTRL!` | `( x k -- )` | F | input k's 4 bits of CTRL: bit 0 EN, 1 LEVEL, 2 POL, 3 FILTER |
| `EXT-FILTER` | `( f k -- )` | F | input k debounced (f true) or not |
| `EXT-IO` | `( -- a )` | F | the four interrupt inputs (LED0 .. LED3's pins): +0 PINS, +4 FLAGS, +8 CTRL (4 bits per input k at 4k: EN, LEVEL, POL, FILTER) |
| `EXT-IRQ` | `( f k -- )` | F | input k's flag interrupts (f true: EN) or not |
| `EXT-MODE` | `( mode k -- )` | F | input k's event (its LEVEL and POL): 0 a falling edge, 1 a rising edge, 2 the level low, 3 the level high |
| `EXT?` | `( k -- f )` | F | input k (0 .. 3) had its event since it was last asked (clears it) |
| `EXT@` | `( -- x )` | F | the inputs now: bits 3..0 (1 high) |
| `FLASH-IO` | `( -- a )` | F | the SPI flash: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE |
| `FONT` | `( n f -- )` |  | Load font n from the card (the range FONTS) into font f (0 .. 7) of the font RAM. |
| `FONT-ADDR` | `( f -- a )` | F | the address of font f (0 .. 7) in the font RAM: FONT-RAM + 2048 f |
| `FONT-RAM` | `( -- a )` | F | the font RAM: fonts 0 .. 7, 2 KB each, font f at FONT-RAM + 2048 f (4 .. 7 blank at the start, free for programs) |
| `FRAME-WAIT` | `( -- )` | F | wait for the next frame interrupt (FRAMES + 1: the vertical blank starts); the other tasks run meanwhile |
| `FRAMES` | `( -- a )` |  | Variable: the number of video frames since COLD (counted by the frame interrupt, VSYNC-RATE per second); JIFFIES is the same. |
| `G-COL` | `( col -- )` |  | Make a column of blocks show graphics. |
| `G-RECT` | `( x y w h colour -- )` | F | a filled rectangle: x y its top left corner, w h its size; the blitter fills it (BFILL, waited for), else FILL a row at a time |
| `G-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show graphics. |
| `G-XY` | `( col row -- )` |  | Make one 8x8 block show graphics: 1 LAYER-XY!. |
| `GAIN!` | `( l r -- )` | F | the volume, left and right, 0 .. 65535 each: 32768 is 1.0 (as at COLD), 16384 half as loud, 0 silent, 65535 almost twice (loud sounds held at the limits). For all of the sound: the queue, the banks and the tone, on the speaker and the HDMI cable (the hardware's two multipliers) |
| `GAIN@` | `( -- l r )` | F | the volume, left and right (GAIN!) |
| `GRAB` | `( x y p -- )` | F | the 16 x 16 pixels of the graphics (PIXEL-RAM) at x y (0 .. 624, 0 .. 464) into pattern p: draw a sprite with P! P-LINE G-RECT .., then GRAB it |
| `GRAPHIC` | `( -- )` |  | Make the whole screen show graphics (every block): 1 LAYER-ALL. After CLS, not before: CLS and every character written make their blocks text again. |
| `GUI-CODE` | `( -- a )` |  | Variable: the GUI running now, by its code: 0 none, 1 LCARS (another GUI takes a code of its own). A GUI sets it when it starts and sets it to 0 when it ends (0 at COLD). |
| `GUI-XT` | `( -- a )` |  | Variable: the xt that starts the GUI loaded last, 0 none (at COLD). A GUI sets it when it is loaded; GUI-XT @ ?DUP IF EXECUTE THEN starts it. |
| `HDMI` | `( -- n )` | F | for SOUND-TO: the HDMI cable (the TV or the monitor) |
| `I2C-GET` | `( -- b )` | F | a byte from the device, and another one wanted (ACK) |
| `I2C-IO` | `( -- a )` | F | the real-time clock's I2C bus: +0 CMD, +4 STATUS (bit 0 SECF, 1 SQW, 2 BUSY, 3 NAK, 15..8 the byte read), +8 DIV, +12 SECS, +16 CTRL (bit 0 SECIE: SECF interrupts, line 15) |
| `I2C-LAST` | `( -- b )` | F | the last byte from the device (NACK), then a STOP |
| `I2C-PUT` | `( b -- f )` | F | a byte to the device; true: it answered (ACK) |
| `I2C-READ` | `( a n reg dev -- f )` | F | n bytes (1 or more) of device dev's registers, from reg on, into a; false: the device did not answer (a is not changed) |
| `I2C-RESET` | `( -- )` | F | nine clocks and a STOP: frees the bus from a device that was cut off in the middle of sending |
| `I2C-START` | `( dev rw -- f )` | F | a START (a repeated one when the bus is ours), then the address of device dev (0 .. 127) to write (rw 0) or to read (rw 1); true: it answered |
| `I2C-STOP` | `( -- )` | F | a STOP: the bus is free |
| `I2C-WRITE` | `( a n reg dev -- f )` | F | the n bytes at a into device dev's registers, from reg on; false: the device did not answer |
| `I2C?` | `( dev -- f )` | F | device dev answers on the bus |
| `IRQ-OFF` | `( line -- )` | F | keep interrupt line 0 .. 15 from interrupting (its MASK bit 0); the device still asks (PENDING) |
| `IRQ-ON` | `( line -- )` | F | let interrupt line 0 .. 15 interrupt (its MASK bit 1; the device must enable its interrupt too). The lines: 0 display line, 1 frame, 2 sound, 3 timer 0, 4 Ethernet, 6 serial port, 7 input 0, 8 second serial port, 9 input 1, 10 keyboard, 11 input 2, 12 timer 1, 13 input 3, 14 buttons, 15 real-time clock |
| `IRQC-IO` | `( -- a )` | F | the interrupt controller: +0 PENDING, +4 MASK, +8 NUMBER, +12 ISR / EOI |
| `JIFFIES` | `( -- a )` |  | Variable: the jiffies since COLD, one each vertical sync (the frame interrupt); the same as FRAMES. |
| `KBD-IO` | `( -- a )` | F | the keyboard and the mouse: +0 STATUS, +4 KEYS0, +8 KEYS1, +12 MOUSE, +16 BUTTONS, +20 LEDS, +24 CTRL |
| `KEY-DELAY` | `( -- a )` | F | Variable: the ms a key is held before it repeats (500 at COLD; 0: no repeat). The kernel's keyboard handler and timer 0 keep it in DRIVERS + $78. |
| `KEY-RATE` | `( -- a )` | F | Variable: the ms between the repeats of a held key (33 at COLD: 30 a second) |
| `LAYER!` | `( n -- )` |  | What EMIT and T! write from now on has the LAYER n (bits 13 .. 12 of COLOURS): 0 the text alone (at the start), 1 the graphics alone (the text is there, unseen), 2 the graphics over the text, 3 the ink over the graphics, the paper behind them. In 2 and 3 a pixel is mixed with what is behind it by its colour's alpha (ALPHA!; colour 0 is transparent). |
| `LAYER-ALL` | `( n -- )` |  | Give every block the LAYER n (0 .. 3, see LAYER!); the characters stay. |
| `LAYER-XY!` | `( n col row -- )` |  | Give one 8x8 block the LAYER n (0 .. 3, see LAYER!); its character stays. |
| `LAYER-XY@` | `( col row -- n )` |  | The LAYER of one 8x8 block (0 outside the screen). |
| `LAYER@` | `( -- n )` |  | The LAYER of what EMIT and T! write (see LAYER!). |
| `LOUDNESS` | `( -- a )` | F | the height of TONE's square wave: 0 .. 32767 (8000 at COLD) |
| `MILLIS` | `( -- a )` |  | Variable: the milliseconds since COLD, counted by timer 0's interrupt (vector 19). |
| `MONO` | `( -- )` | F | the queue and the sample memory take mono samples, each for left and right: as at COLD |
| `MOUSE-ARROW` | `( p -- )` | F | an arrow into pattern p: white with a black edge, its tip at column 0, row 0 (the hot spot 0 0) |
| `MOUSE-BUTTON?` | `( n -- f )` | F | button n (0 left, 1 right, 2 middle) is held down now |
| `MOUSE-BUTTONS` | `( -- a )` | F | Variable: the buttons held now: bit 0 left, 1 right, 2 middle |
| `MOUSE-CELL` | `( -- col row )` | F | the text cell under the pointer (col 0 .. 79, row 0 .. 59) |
| `MOUSE-CLICK?` | `( n -- f )` | F | button n (0 left, 1 right, 2 middle) went down since the last MOUSE-CLICK? n (or MOUSE-ON); the frame interrupt counts the presses, so none is lost however late this asks |
| `MOUSE-CLICKS` | `( -- a )` | F | three cells: the presses of the left, right and middle button, counted by the frame interrupt |
| `MOUSE-FLAGS` | `( -- a )` | F | Variable: bit 0 the mouse is followed, bit 1 sprite 0 is the pointer; MOUSE-ON, MOUSE-SHOW, MOUSE-HIDE and MOUSE-OFF set it |
| `MOUSE-HIDE` | `( -- )` | F | hide the pointer; the mouse is still followed |
| `MOUSE-HOT` | `( -- a )` | F | two cells: the pixel of the pointer's pattern that is at MOUSE-X |
| `MOUSE-OFF` | `( -- )` | F | the mouse no longer followed, the pointer (sprite 0) hidden |
| `MOUSE-ON` | `( -- )` | F | follow the mouse and show its pointer (an arrow, pattern 31, as sprite 0) in the middle of the screen |
| `MOUSE-POINTER` | `( p hx hy -- )` | F | sprite 0 the pointer: pattern p, its pixel hx hy (column, row) at MOUSE-X MOUSE-Y; shown, and the mouse followed |
| `MOUSE-SEEN` | `( -- a )` | F | three cells: MOUSE-CLICKS as MOUSE-CLICK? saw them last |
| `MOUSE-SHOW` | `( -- )` | F | show the pointer again (after MOUSE-HIDE) |
| `MOUSE-WHEEL` | `( -- a )` | F | Variable: the wheel's clicks, summed (one way +, the other -) |
| `MOUSE-WHEEL?` | `( -- n )` | F | the wheel, one of its clicks after the other: 1 up (away from you), -1 down, 0 no more. The frame interrupt counts them, so none is lost |
| `MOUSE-X` | `( -- a )` | F | Variable: the pointer's x, 0 .. 639 (the frame interrupt moves it; a store puts the pointer there) |
| `MOUSE-XY!` | `( x y -- )` | F | put the pointer at x y (kept on the screen by the next move) |
| `MOUSE-Y` | `( column, row )` | F |  |
| `MOUSE@` | `( -- x y buttons )` | F | where the pointer is, and the buttons held now (bit 0 left, 1 right, 2 middle) |
| `MS` | `( n -- )` | F | the task sleeps n milliseconds (timer 0 wakes it); the other tasks run meanwhile, and with none awake the processor WAITs. n <= 0: only a PAUSE |
| `NOTE` | `( hz ms -- )` | F | TONE, and wait until it has sounded (a tune: NOTE after NOTE; hz 0 a rest) |
| `NOW` | `( -- secs )` | F | the seconds since 2020-01-01, a time stamp (.STAMP shows it): read again when midnight came between |
| `P!` | `( x y colour -- )` |  | Set a pixel (x 0..639, y 0..479; outside: nothing). |
| `P-HLINE` | `( x0 x1 y colour -- )` |  | Draw a horizontal line from x0 to x1 (either order), clipped to the screen. |
| `P-LINE` | `( x0 y0 x1 y1 colour -- )` |  | Draw a line between two points (Bresenham); pixels outside the screen are left out. |
| `P-RECT` | `( x y w h colour -- )` | F | a rectangle's outline: x y its top left corner, w h its size (nothing when w or h is below 1) |
| `P-VLINE` | `( x y0 y1 colour -- )` |  | Draw a vertical line from y0 to y1 (either order), clipped to the screen. |
| `P@` | `( x y -- colour )` |  | A pixel's colour (0 outside the screen). |
| `PAL!` | `( x n -- )` | F | colour n of the palette is x, $00BBGGRR, solid (its alpha 255) |
| `PAL-START` | `( n1 n2 -- )` | F | the colours n1 .. n2 - 1 as at the start (0 256 PAL-START: all) |
| `PALETTE` | `( -- a )` | F | the palette: 256 colours, a cell each, $AABBGGRR (alpha, blue, green, red), write only. At the start a colour's number is $VH: V the brightness, 0 .. 11, H the hue (0 grey, 1 red .. 4 yellow .. 7 green .. 9 cyan .. 12 blue .. 14 magenta); $00 is transparent, $0F black, $71 the pure red, $B0 white. $C0 .. $FF are the 8 colours of LCARS in 8 shades each (192 + 8 c + s) |
| `PATTERN` | `( p -- a )` | F | where pattern p (0 .. 31) is in PATTERN-RAM: 16 rows of 16 bytes |
| `PATTERN!` | `( a p -- )` | F | 256 bytes at a (16 rows of 16 colour numbers) into pattern p |
| `PATTERN-FILL` | `( colour p -- )` | F | every pixel of pattern p the colour (0: all transparent) |
| `PATTERN-PIXEL!` | `( colour c r p -- )` | F | the pixel at column c, row r (0 .. 15) of pattern p |
| `PATTERN-RAM` | `( -- a )` | F | the sprites' 32 patterns of 16 x 16 bytes (write only): pattern p, row r, column c at PATTERN-RAM + 256 p + 16 r + c |
| `PERF` | `( i*x xt -- j*x )` | F | run xt with the counters, then show them (.PERF): e.g. ' WORDS PERF, or 1300 ' LOAD PERF |
| `PERF-IO` | `( -- a )` | F | the performance counters: +0 CTRL (bit 0 RUN; write bit 1 = 1: clear), +4 TICKS, +8 STEPS, +12 MEMWAIT, +16 LUWAIT, +20 EMPTY, +24 JUMPS, +28 LOADS, +32 STORES, +36 FORWARDS, +40 SBWAIT |
| `PERF-START` | `( -- )` | F | every counter to 0, and counting |
| `PERF-STOP` | `( -- )` | F | stop counting; the counts stay (PERF@, .PERF) |
| `PERF@` | `( n -- u )` | F | counter n: 1 TICKS, 2 STEPS, 3 MEMWAIT, 4 LUWAIT, 5 EMPTY, 6 JUMPS, 7 LOADS, 8 STORES, 9 FORWARDS (loads answered by the store buffer or the stack cache), 10 SBWAIT (ticks of MEMWAIT spent waiting for the store buffer) |
| `PIXEL-RAM` | `( -- a )` | F | the pixels: 480 lines of 640 bytes, x y at PIXEL-RAM + 640 y + x |
| `RTC!` | `( sec min hour day month year -- f )` | F | set the DS3231 (not the clock: TIME! and DATE! set both), and clear its OSF; its second starts now: SQW ticks a second later; false: it did not answer |
| `RTC-ADDR` | `( -- dev )` | F | the DS3231's I2C address |
| `RTC-BUF` | `( -- a )` | F | 8 bytes: the DS3231's registers, as RTC@ and RTC! move them |
| `RTC-C!` | `( x i -- )` | F | byte i of RTC-BUF |
| `RTC-C@` | `( i -- x )` | F | byte i of RTC-BUF |
| `RTC-FOUND` | `( -- a )` | F | Variable: true when RTC-LOAD found the DS3231 (TIME! and DATE! then set it too) |
| `RTC-LOAD` | `( -- )` | F | the clock (CLOCK, DAYS) from the DS3231, at the start of its next second, and CLOCK-RTC set when its SQW ticks (then its interrupt counts the seconds: SECIE on); prints the time it took (nothing without a DS3231). COLD does it. |
| `RTC-LOST?` | `( -- f )` | F | the DS3231's oscillator stopped since its time was set (OSF: no battery, or a new one), so its time is wrong |
| `RTC-SQW` | `( -- )` | F | the DS3231's SQW a 1 Hz square wave (CONTROL 0: the oscillator runs on the battery too, no alarm interrupts) |
| `RTC-TEMP` | `( -- n )` | F | the DS3231's temperature in quarters of a degree Celsius (it measures it every 64 s, to correct its crystal) |
| `RTC@` | `( -- sec min hour day month year true \| false )` | F | the DS3231's time and date; false: it did not answer |
| `S-HFLIP` | `( -- x )` | F | a bit of a sprite's LOOK: left and right swapped |
| `S-ON` | `( -- x )` | F | a bit of a sprite's LOOK: the sprite is shown |
| `S-VFLIP` | `( -- x )` | F | a bit of a sprite's LOOK: top and bottom swapped |
| `S-X2` | `( -- x )` | F | a bit of a sprite's LOOK: twice as wide (each pixel 2 wide: 32 pixels) |
| `S-Y2` | `( -- x )` | F | a bit of a sprite's LOOK: twice as high (each pixel 2 high: 32 lines) |
| `S1-BUTTON` | `( -- )` | F | S1 a button for BUTTON?, no longer the reset (S1-RESET: the reset again; until then only a new bitstream or power brings the reset back) |
| `S1-RESET` | `( -- )` | F | S1 the reset again (held: the whole computer starts again) |
| `SAMPLE` | `( n -- )` | F | one sample, -32768 .. 32767, into the sound's queue, for left and right, in MONO or STEREO; waits while the queue is full (SOUND-ON first) |
| `SAMPLE-RAM` | `( -- a )` | F | the sound's sample memory (write only), 512 samples a bank: STEREO, bank 0 at +0, bank 1 at +$800, one stereo sample a cell (32-bit stores); mono, bank 0 at +0, bank 1 at +$400, two samples to a cell |
| `SAMPLE-RATE` | `( -- u )` | F | the samples a second: 48,000 with HDMI, else CPU-HZ / (128 DIV), 46,875 (DIV 7) |
| `SAMPLE2` | `( l r -- )` | F | a stereo sample, left and right (-32768 .. 32767 each), into the queue; waits while it is full (STEREO and SOUND-ON first) |
| `SCREEN-RESTORE` | `( a -- )` |  | Put a screen saved by SCREEN-SAVE back, exactly as it was. |
| `SCREEN-SAVE` | `( a -- )` |  | The whole screen into 19,224 bytes at a: the text (60 rows of 80 cells with their LAYERs), the text window and its scroll, the cursor, the colours. |
| `SD-BLOCKS` | `( -- u )` |  | The card's capacity in 512-byte blocks (0: no card). |
| `SD-CID` | `( -- addr )` |  | The card's CID register (16 bytes). |
| `SD-CSD` | `( -- addr )` |  | The card's CSD register (16 bytes). |
| `SD-ERASE` | `( lba n -- ior )` |  | Tell the card that its n blocks from lba on hold nothing any more (CMD32, 33, 38). |
| `SD-ERRORS` | `( -- addr )` |  | How often a CRC was wrong between the SD card and the board since `COLD`, reading or writing; each time it was done again. |
| `SD-INFO` | `( -- )` |  | Print the card's type, capacity, maker, product, serial and date. |
| `SD-INIT` | `( -- ior )` |  | Start the card (again, e.g. after changing it). |
| `SD-IO` | `( -- a )` | F | the microSD card: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE |
| `SD-READ` | `( addr lba -- ior )` |  | Read the card's 512-byte block lba to addr; ior 0 if it worked. |
| `SD-READS` | `( addr lba n -- ior )` |  | Read n of the card's 512-byte blocks from lba on to addr in one command (CMD18). |
| `SD-WRITE` | `( addr lba -- ior )` |  | Write 512 bytes from addr to the card's block lba. |
| `SD-WRITES` | `( addr lba n -- ior )` |  | Write n blocks of 512 bytes from addr to the card's from lba on in one command (CMD25): about as many times faster as there are blocks, up to the bus. |
| `SERIAL-FAST` | `( -- u )` | F | the fast transfer's baud: 16 ticks a bit, the serial port's least |
| `SND-EMPTY?` | `( -- f )` | F | the ring is empty: the handler has taken all of it |
| `SND-PUT` | `( x -- )` | F | a stereo sample (left in bits 15..0, right in bits 31..16) into the ring; waits while it is full |
| `SND-PUT2` | `( l r -- )` | F | a left and a right sample (-32768 .. 32767 each) into the ring |
| `SND-ROOM` | `( -- n )` | F | the samples the ring still takes |
| `SND-START` | `( a u -- )` | F | the ring at a (a cell boundary), u bytes (a power of 2, 4096 at least), empty; the banks start, silent until the ring has samples (STEREO, BLEN 512, SOUND-ON, their interrupt) |
| `SND-STOP` | `( -- )` | F | the banks stopped (PLAY, their interrupt off), MONO again if it was |
| `SND-UNDER` | `( -- n )` | F | the samples played as silence since SND-START: the ring was empty |
| `SND-VARS` | `( -- a )` | F | the ring's state (SNDVARS): +0 its address, +4 its size - 1, +8 its head (SND-PUT), +12 its tail (the handler), +16 the samples of silence |
| `SND-WAIT` | `( -- )` | F | wait until the ring is empty and its last samples have been played |
| `SOUND-IO` | `( -- a )` | F | the sound: +0 DATA, +4 STATUS, +8 CTRL (bit 0 the speaker, bit 4 HDMI, bit 5 stereo), +12 DIV, +16 TONE, +20 LEN, +24 BSTATUS, +28 BLEN, +32 READY, +36 VOL |
| `SOUND-OFF` | `( -- )` | F | the tone stopped, the amplifier off (HDMI stays: silent) |
| `SOUND-ON` | `( -- )` | F | the sound on, where SOUND-OUT says: the amplifier for SPEAKER, the sound in the picture for HDMI (TONE, NOTE do it) |
| `SOUND-OUT` | `( -- a )` | F | where the sound goes: SPEAKER, HDMI or both (at COLD HDMI, or SPEAKER while S2 is held); SOUND-TO sets it |
| `SOUND-TO` | `( n -- )` | F | the sound to SPEAKER, HDMI, both (3) or none (0). HDMI sends the picture as HDMI with the sound in it (from the next frame), at 48,000 samples a second; without it the picture is DVI, as before. The speaker's amplifier stays on if it was and SPEAKER is in n |
| `SPARE-RAM` | `( -- a )` | F | the screen region's free memory, $7DB000 .. $7FFBEF (150,512 bytes), right after the pixels: for tiles and pictures off the screen, which BLIT and BLIT-KEY copy onto it. $7FFBF0 .. $7FFFFF is BLIT's own row (BLIT-ROW) |
| `SPEAKER` | `( -- n )` | F | for SOUND-TO: the board's speaker |
| `SPRITE` | `( x y p n -- )` | F | sprite n shows pattern p at x y: on, not flipped, not enlarged |
| `SPRITE-CLEAR` | `( x n -- )` | F | the bits x of sprite n's LOOK cleared |
| `SPRITE-IO` | `( -- a )` | F | the sprites' registers: +0 SPR_CTRL (bit 0 HOLD, 1 SSIE, 2 SBIE), +4 SPR_STATUS (bit 0 SS, 1 SB, 2 OVER), +8 SS_COLL, +12 SB_COLL |
| `SPRITE-LOOK!` | `( look n -- )` | F | sprite n's LOOK: the pattern (0 .. 31) ORed with S-ON S-HFLIP S-VFLIP S-X2 S-Y2 |
| `SPRITE-LOOK@` | `( n -- look )` | F | sprite n's LOOK |
| `SPRITE-OFF` | `( n -- )` | F | hide sprite n |
| `SPRITE-ON` | `( n -- )` | F | show sprite n |
| `SPRITE-PATTERN` | `( p n -- )` | F | sprite n shows pattern p (the rest of its LOOK stays) |
| `SPRITE-POS` | `( n -- a )` | F | where sprite n's POS is in SPRITE-RAM (its LOOK at a + 4) |
| `SPRITE-RAM` | `( -- a )` | F | the sprite table: sprite n's POS at SPRITE-RAM + 8 n (x bits 10..0, y bits 26..16, both signed), its LOOK at + 4 (bits 4..0 the pattern, S-ON ..) |
| `SPRITE-SET` | `( x n -- )` | F | the bits x of sprite n's LOOK set (S-ON S-HFLIP S-VFLIP S-X2 S-Y2, ORed) |
| `SPRITE-XY!` | `( x y n -- )` | F | put sprite n's top left corner at x y (pixels, -1024 .. 1023) |
| `SPRITE-XY@` | `( n -- x y )` | F | where sprite n's top left corner is |
| `SPRITES-HOLD` | `( -- )` | F | the screen keeps the sprites as they are until SPRITES-SHOW |
| `SPRITES-OFF` | `( -- )` | F | hide all 32 sprites (the mouse's pointer too) |
| `SPRITES-OVER?` | `( -- f )` | F | since the last SPRITES-OVER? a line had more sprites than the hardware had time for (more than 22 wide ones, S-X2): some were left out on it |
| `SPRITES-SHOW` | `( -- )` | F | the sprite table shows again, all changes since SPRITES-HOLD at once, from the next frame |
| `START-COLOUR` | `( n -- x )` | F | colour n as the palette starts with it, $AABBGGRR (as ../display/tools/make_palette.py) |
| `STEREO` | `( -- )` | F | the queue and the sample memory take stereo samples: a cell the left sample in bits 15..0, the right one in bits 31..16 (SAMPLE2) |
| `STEREO?` | `( -- f )` | F | STEREO is on |
| `T!` | `( c row col ink paper -- )` |  | Put character c at row, col in the colours ink (foreground) and paper (background), in the current font. The row is the screen row, as with AT-XY. |
| `T-COL` | `( col -- )` |  | Make a column of blocks (all 60 rows) show text. |
| `T-ROW` | `( row -- )` |  | Make a row of 8x8 blocks show text. |
| `T-WINDOW` | `( top rows -- )` |  | A stripe of text: those rows show text and become the text window (TEXT-WINDOW, so they are cleared), every other row shows graphics. |
| `T-XY` | `( col row -- )` |  | Make one 8x8 block show text: 0 LAYER-XY!. |
| `T1-START` | `( us -- )` | F | timer 1: a period of us microseconds (1 .. 50,000,000), from now on and again and again; T1? tells when one has passed |
| `T1-STOP` | `( -- )` | F | timer 1 stopped |
| `T1-WAIT` | `( -- )` | F | wait until a period of timer 1 has passed (a steady loop: T1-START once, then T1-WAIT each round); the other tasks run meanwhile |
| `T1?` | `( -- f )` | F | a period of timer 1 has passed since the last T1? (or T1-START) |
| `TEXT` | `( -- )` |  | Make the whole screen show text (every block): 0 LAYER-ALL. |
| `TEXT-RAM` | `( -- a )` | F | the text: 60 rows of 80 cells, row r column c at TEXT-RAM + (80 r + c) * 4 (write-through: what is stored there shows) |
| `TEXT-WINDOW` | `( top rows -- )` |  | Make rows top .. top+rows-1 the text window, the rows that scroll (in hardware); then PAGE. Rows outside it keep their text and do not scroll. |
| `TEXT-WINDOW@` | `( -- top rows )` |  | The current text window. |
| `TIME!` | `( sec min hour -- )` | F | set the clock, and the DS3231 when there is one; the second starts now |
| `TIME&DATE` | `( -- sec min hour day month year )` | F | the time and the date of one moment: read again when midnight came between |
| `TIME@` | `( -- sec min hour )` | F | the time of day |
| `TIMER-IO` | `( -- a )` | F | the two timers: +0 T0CTRL, +4 T0PERIOD, +8 T0COUNT, +16 T1CTRL, +20 T1PERIOD, +24 T1COUNT, +32 FREQ |
| `TONE` | `( hz ms -- )` | F | a square wave of hz (0: silence) for ms milliseconds, at LOUDNESS; it goes on by itself (TONE? tells whether it still sounds) |
| `TONE?` | `( -- f )` | F | a tone still sounds |
| `UART-IO` | `( -- a )` | F | the serial port: +0 DATA, +4 STATUS, +8 DIV, +12 CTRL |
| `UART-READ` | `( a n ticks -- left )` | F | n bytes from the serial port to a, by polling (turn its interrupt off first); left of them did not come: none came for that many ticks |
| `UART1-BAUD` | `( u -- )` | F | its speed: u baud (DIV = CPU-HZ / u, rounded, 16 at least: up to 2,625,000 baud); waits until everything is sent first |
| `UART1-CLOSE` | `( -- )` | F | no longer receiving (RXIE off); what is in the queue stays |
| `UART1-CR` | `( -- )` | F | send a CR and an LF |
| `UART1-EMIT` | `( c -- )` | F | send the byte c; while the transmitter's queue (16 bytes) is full the other tasks run |
| `UART1-FLUSH` | `( -- )` | F | wait until everything is sent (TXE); the other tasks run meanwhile |
| `UART1-IO` | `( -- a )` | F | the second serial port (RX pin 20, TX pin 26): +0 DATA, +4 STATUS, +8 DIV, +12 CTRL |
| `UART1-KEY` | `( -- c )` | F | the next byte from the receive queue; waits for it, the other tasks run meanwhile |
| `UART1-KEY?` | `( -- f )` | F | a byte waits in the receive queue |
| `UART1-LOST` | `( -- a )` | F | Variable: the bytes lost because the receive queue was full (0 at COLD and at UART1-OPEN) |
| `UART1-OPEN` | `( u -- )` | F | at u baud: the receive queue empty, OVR and FERR cleared, UART1-LOST 0, receiving (RXIE, interrupt line 8) |
| `UART1-STATUS` | `( -- x )` | F | its STATUS: bit 0 RXA, 1 TXF, 2 TXE, 3 OVR, 4 FERR, bits 15..8 the bytes in the receiver's hardware queue, 23..16 in the transmitter's |
| `UART1-TERM` | `( -- )` | F | a terminal on the second serial port (UART1-OPEN it first): what comes is shown (EMIT), the keys typed are sent; Ctrl-X ends it |
| `UART1-TYPE` | `( a u -- )` | F | send the u bytes at a |
| `VIDEO-IO` | `( -- a )` | F | the video registers: +$20 text_base, +$24 pixel_base, +$28 IRQ_LINE, +$2C IRQ_CTRL, +$30 IRQ_STATUS, +$34 LINE, +$38 SCROLL |
| `VSYNC-RATE` | `( -- a )` |  | Variable: the vertical sync rate, the jiffies a second (60): the clock counts a second each VSYNC-RATE jiffies. |
| `WHEEL-SEEN` | `( -- a )` | F | Variable: MOUSE-WHEEL as far as MOUSE-WHEEL? has given it |
| `WHEEL-SKIP` | `( -- )` | F | the clicks of the wheel up to now forgotten |

## EDITOR

102 words.

| word | stack | flags | description |
|---|---|---|---|
| `(ED-SAVE)` | `( -- )` | F | ED-BUF onto the card as block ED-BLK, then read back (its new version and CRC) |
| `ED-#HOTS` | `( -- a )` | F | how many of ED-HOTS are filled |
| `ED-.0R` | `( u w -- )` | F | u in w decimal digits, with leading 0s |
| `ED-.R` | `( u w -- )` | F | u in decimal, right-aligned in w columns |
| `ED-ALERT` | `( -- )` | F | write in black on pink (CHANGED in the header) |
| `ED-ALL?` | `( -- a )` | F | true: draw all 56 lines next time (else the cursor's lines only) |
| `ED-ARMED?` | `( -- a )` | F | true: F12 was pressed with changes: once more ends without them |
| `ED-ASK` | `( a n u0 -- u true \| false )` | F | a number typed in the status row after the prompt a n, u0 to start with (a digit first replaces it, Backspace edits it): Enter takes it, Esc gives up |
| `ED-AT` | `( col row -- )` | F | write there next |
| `ED-ATTR` | `( -- a )` | F | the colours the editor writes in: ink << 24 + paper << 16 (font 0) |
| `ED-BACK` | `( -- )` | F | Page Up: the block 2 before (a source block's source block before it) |
| `ED-BLANK?` | `( l -- f )` | F | line l all spaces |
| `ED-BLK` | `( -- a )` | F | the block being edited |
| `ED-BRIGHT` | `( -- )` | F | write in pale yellow on dark grey (the status row's messages) |
| `ED-BS` | `( -- )` | F | backspace: the character left of the cursor out (overwrite: blank) |
| `ED-BUF` | `( -- a )` | F | the copy of the block being edited, 4 KB |
| `ED-CELL` | `( col row -- a )` | F | the screen cell col row in the text memory |
| `ED-CHANGE` | `( -- )` | F | ED-BUF was changed |
| `ED-CHANGED?` | `( -- a )` | F | true: ED-BUF has changes not written to the card |
| `ED-CLICK` | `( -- x )` | F | a click where the pointer is: on the title (row 0) or a line of the text (rows 2 .. 57) the cursor there (x 0); on a function key of the bottom row (or PgUp, Dn) that key, x; anywhere else nothing (x 0) |
| `ED-COL` | `( -- a )` | F | the cursor in the text: its column, 0 .. 71 |
| `ED-COLOURS` | `( ink paper -- )` | F | the colours to write in (of the palette) |
| `ED-CURSOR` | `( -- )` | F | the screen's cursor (KEY shows it) where the editor's is |
| `ED-CURSOR-XY` | `( -- col row )` | F | the screen cell of the editor's cursor |
| `ED-DEL` | `( -- )` | F | the character at the cursor out, the rest of the line to the left |
| `ED-DEL-LINE` | `( -- )` | F | F6: the cursor's line out, the lines below one up |
| `ED-DONE?` | `( -- a )` | F | true: EDIT ends |
| `ED-DRAW` | `( -- )` | F | draw what changed: the rows around the text always, the lines all or only the cursor's (and the one it left) |
| `ED-DRAW-LINE` | `( l -- )` | F | draw line l (screen row l + 2) |
| `ED-EMIT` | `( c -- )` | F | the character c at ED-X ED-Y (a control code as a space; past column 79 nothing); then the next column |
| `ED-EOL` | `( -- )` | F | spaces to the end of the row |
| `ED-EXIT` | `( -- )` | F | F12: end (with changes: only when pressed twice) |
| `ED-FKEY` | `( a n u -- )` | F | the function key u in the bottom row: its number, its name (a click on them presses it) |
| `ED-FLASH` | `( f -- )` | F | the cursor's cell flashing (true) or not (FLASH: bit 14) |
| `ED-FLIP` | `( -- )` | F | F10: the shadow block, from a shadow block back to its source block; the cursor stays on its line and column (a shadow line documents the same line) |
| `ED-FRAME` | `( -- )` | F | write in periwinkle on black (the bars around the text) |
| `ED-FRESH?` | `( -- a )` | F | true: ED-ASK shows its first number, the first digit replaces it |
| `ED-GAP` | `( -- )` | F | write on black (the gaps between the function keys) |
| `ED-GO` | `( u -- )` | F | edit block u instead (refused while there are changes) |
| `ED-GO?` | `( u -- f )` | F | edit block u instead (refused while there are changes); f: done |
| `ED-HEAD` | `( -- )` | F | write in black on pastel blue (the header's labels) |
| `ED-HEADER` | `( -- )` | F | draw row 0 |
| `ED-HERE` | `( -- a )` | F | the cursor's character in ED-BUF |
| `ED-HOT` | `( col x -- )` | F | a click from column col to ED-X (not including it) presses key x |
| `ED-HOT@` | `( col -- x )` | F | the key a click at column col of the bottom row presses (0: none) |
| `ED-HOTS` | `( -- a )` | F | the bottom row's places a click presses a key at: 14 of 3 cells, the first column, the column after the last, the key (ED-KEYS fills it) |
| `ED-INPUT` | `( -- )` | F | write in green on dark grey (a number typed in the status row) |
| `ED-INS-LINE` | `( -- )` | F | F5: a blank line at the cursor, the lines below one down (the last line must be blank) |
| `ED-INSERT?` | `( -- a )` | F | true: a character goes in before the cursor, false: over it |
| `ED-K-CLICK` | `( -- x )` | F | what ED-WAIT gives for a click of the left button (no key's code) |
| `ED-KEY` | `( x -- )` | F | a key: a click (ED-K-CLICK; on the bottom row its key), the function keys, Insert, Page Up / Down, then the title's or the text's keys |
| `ED-KEYNAME` | `( -- )` | F | write in black on lavender (a function key's name) |
| `ED-KEYNUM` | `( -- )` | F | write in pink on black (a function key's number) |
| `ED-KEYS` | `( -- )` | F | draw row 59 |
| `ED-LANG-NAME` | `( n -- a n )` | F | the name of a block's language (its format), 6 characters |
| `ED-LAST` | `( a n -- u )` | F | the index after the last character (not a space) of a n |
| `ED-LINE` | `( l -- a )` | F | line l of ED-BUF |
| `ED-LOAD` | `( u -- )` | F | block u into ED-BUF (not a source block: a new one), the cursor at its start; SCR = u |
| `ED-LOOP` | `( -- )` | F | draw, wait for a key or a click, do it; until F12 |
| `ED-MARK` | `( -- )` | F | write in black on pale yellow (the cursor's column and line marked) |
| `ED-MOUSE-OFF` | `( -- )` | F | EDIT ends: the mouse as EDIT found it |
| `ED-MOUSE-ON` | `( -- )` | F | EDIT starts: the mouse followed and its pointer shown (where it was, when it was already followed), no click from before |
| `ED-MOUSE-WAS` | `( -- a )` | F | MOUSE-FLAGS as EDIT found them (put back at the end) |
| `ED-MSG` | `( -- a )` | F | the message in the status row: its address and length (2 cells) |
| `ED-NEW` | `( u -- )` | F | ED-BUF a new source block u: the magic, the header 0 (an even block: its shadow block u + 1), the title and the text blank |
| `ED-NEXT-LANG` | `( -- )` | F | F9: the block's language (its format), the other one: 0 FORTH, 1 Scheme (lisp.md) |
| `ED-NEXT-TYPE` | `( -- )` | F | F7: the block's type, the next one: 0 ordinary, 1 a part, 2 an application, 4 documentation, 0 again (3 is a directory's) |
| `ED-NORMAL` | `( -- )` | F | write in green on black (the text and the title) |
| `ED-NUM` | `( -- )` | F | write in peach on black (the line numbers) |
| `ED-OLDROW` | `( -- a )` | F | the cursor's line when it was drawn last |
| `ED-ON` | `( -- )` | F | Page Down: the block 2 after |
| `ED-PARTNER` | `( -- u )` | F | where F10 goes: the shadow block, or with none the other block of the pair (even u: u + 1, odd u: u - 1) |
| `ED-PRINTABLE?` | `( x -- f )` | F | a character that goes into the text (32 .. 126, 160 .. 255) |
| `ED-PUT` | `( c -- )` | F | a character at the cursor (inserted or over it), the cursor on |
| `ED-RESTORE` | `( -- )` | F | F3: the block again as it is on the card (the changes lost) |
| `ED-ROW` | `( -- a )` | F | the cursor in the text: its line, 0 .. 55 |
| `ED-RULE` | `( -- )` | F | write in lavender on black (the ruler) |
| `ED-RULER` | `( -- )` | F | draw row 1 |
| `ED-RULER-CHAR` | `( i -- c )` | F | the ruler over column i: the tens, + at the fives, dots |
| `ED-SAVE` | `( -- )` | F | F2: write the block |
| `ED-SAY` | `( a n -- )` | F | the message to show in the status row (until the next key) |
| `ED-SCREEN` | `( -- a )` | F | the screen as EDIT found it (SCREEN-SAVE), 19,224 bytes |
| `ED-SET` | `( a n u0 offset -- )` | F | F4, F11: ask for a block number (u0 to start with), into the header at offset (a change only when it differs) |
| `ED-SHADOW-U0` | `( -- u )` | F | F11 starts with: the shadow block; none: an even block u + 1 |
| `ED-SHADOW?` | `( -- f )` | F | the block is a shadow block: odd and no shadow block of its own |
| `ED-SHADOW@` | `( -- u )` | F | the shadow block in ED-BUF's header (0: none) |
| `ED-SPACES` | `( n -- )` | F | n spaces (none for n < 1) |
| `ED-STAMP` | `( secs -- )` | F | a time stamp (the seconds since 2020-01-01): yyyy-mm-dd hh:mm |
| `ED-STAT` | `( -- )` | F | write in pale cyan on dark grey (the status row) |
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
| `ED-WAIT` | `( -- x )` | F | the next key (EKEY), or ED-K-CLICK for a click of the left button; or a click of the wheel (WHEEL-KEY); the cursor flashes meanwhile |
| `ED-X` | `( -- a )` | F | where the editor writes next: the column |
| `ED-Y` | `( -- a )` | F | where the editor writes next: the row |

## FILE

392 words.

| word | stack | flags | description |
|---|---|---|---|
| `#BAD` | `( q1 q2 -- n )` | F | how many of the blocks q1 .. q2 are damaged |
| `#BEHIND` | `( b row -- n )` | F | how many pieces go beyond the file's block b |
| `#H` | `( -- n )` | F | how many files can be open at once |
| `(ADD)` | `( u n len kind format d a n' -- )` | F | a new entry named a n' in directory d: blocks u .. u + n - 1, len bytes, that kind and format |
| `(APPEND)` | `( a n -- h )` | F | APPEND-FILE's work |
| `(CKPT)` | `( -- )` | F | CHECKPOINT's work |
| `(CLOSE)` | `( h -- )` | F | CLOSE-FILE's work |
| `(COPY)` | `( a1 n1 a2 n2 -- )` | F | the file or the directory of path 1, with all that is in it, also under path 2 |
| `(COW)` | `( -- )` | F | COW's work, for C-H |
| `(CP)` | `( buf from to -- )` | F | all bytes of an open file into another one, through a buffer of 128 KB; its kind, format and two cells |
| `(CPF)` | `( a n h -- )` | F | the open file h also under the path a n; h is closed |
| `(CPTREE)` | `( a n row -- )` | F | the directory also under the path a n, which is new (else -268) and not in the directory itself (else -266), if there is room (else -271). An error, a Ctrl-C: what was copied is deleted again |
| `(CREATE)` | `( size a n mode -- h )` | F | a new file; size -1: not known. One that has the name already stays until this one is closed |
| `(DEL)` | `( a n -- )` | F | DELETE-FILE's |
| `(FLUSH)` | `( h -- )` | F | FLUSH-FILE's work |
| `(GONE)` | `( row -- )` | F | GONE's work |
| `(H-COMMIT)` | `( h -- )` | F | H-COMMIT's work |
| `(IMPORT)` | `( row old up -- )` | F | one entry of an old directory block into a row of the table, in directory up; old: its address |
| `(IN-LOG)` | `( q -- f )` | F | block q is there, or one of the two behind it (a single damaged block does not end the log) |
| `(INC)` | `( buf -- )` | F | INCLUDED's work; an error in a line closes the file |
| `(LINE)` | `( a u h -- u2 f )` | F | READ-LINE's work: as many bytes at once as the buffer has, up to the LF |
| `(LOG-WRITE)` | `( type -- )` | F | LOG-WRITE's work |
| `(LS)` | `( e -- )` | F | LS: an entry's name, / after a directory's, in columns of 16; a new line when it would go past column 79 |
| `(MAP)` | `( fb e -- u n )` | F | the file's block fb is in the piece e: block u of the card, n in a row from there on |
| `(MKDIR)` | `( a n -- )` | F | MKDIR, the path at a n |
| `(MOUNT)` | `( -- )` | F | the table from the log; the first time a new log |
| `(MV)` | `( a1 n1 a2 n2 -- )` | F | the entry of path 1 gets path 2; a directory cannot go into itself (-266) |
| `(OPEN-FILE)` | `( a n mode -- h )` | F | OPEN-FILE's work |
| `(POS)` | `( h -- u )` | F | FILE-POSITION's |
| `(PWD)` | `( d -- )` | F | the path of directory d below the root: /name/name |
| `(READ)` | `( a u h -- u2 )` | F | READ-FILE's work |
| `(RENAME)` | `( d a n row -- )` | F | the entry gets the name a n in directory d |
| `(RESIZE)` | `( ud h -- )` | F | RESIZE-FILE's work |
| `(RM)` | `( row -- )` | F | an entry away: a file, or an empty directory (-270) |
| `(RMTREE)` | `( row -- )` | F | RMTREE's work. Nothing is deleted when one of the files is open; a Ctrl-C waits until all is done |
| `(SAVE-ROW)` | `( row -- )` | F | SAVE-ROW's work |
| `(SEEK)` | `( ud h -- )` | F | REPOSITION-FILE's: up to the file's end (-36) |
| `(SIZE)` | `( h -- u )` | F | FILE-SIZE's |
| `(TIDY)` | `( buf -- )` | F | the small files of hardly used 4 MB moved, by SEG-T |
| `(TR-ALL)` | `( row -- )` | F | the directory away with all that is in it |
| `(U-SAVE)` | `( -- )` | F | the row U-ROW and its pieces into the log |
| `(UNDEL)` | `( d a n -- )` | F | UNDELETE's work (not there, or its blocks were used again: -266) |
| `(UNDELETE)` | `( a n -- )` | F | UNDELETE, the path at a n |
| `(WRITE)` | `( a u h -- )` | F | WRITE-FILE's work |
| `(ZEROS)` | `( buf n h -- )` | F | n bytes 0 at the file's end; 32 KB of them at buf |
| `.ENTRY` | `( e -- )` | F | a line of DIR: name, kind, format, first block, blocks, bytes, when it was written: 79 columns. A name of 20 characters or more has a line of its own |
| `.L` | `( a n w -- )` | F | a string in a field of w characters: cut, or spaces after it |
| `/H` | `( -- n )` | F | the bytes for each: its address is the fileid |
| `/REC` | `( -- n )` | F | a file's record: 128 bytes, in memory and in the log |
| `>S-NAME` | `( a -- a' n )` | F | a title (32 characters at a) as a name in S-NAME: without the spaces at its end, the others and / as - |
| `?CLOSED` | `( row -- row )` | F | no open file has it (else -280) |
| `?CP-ROOM` | `( d -- )` | F | there are blocks enough for a copy of directory d (else -271) |
| `?FORMAT` | `( e kind format -- e )` | F | record e is of that kind and format (else -273) |
| `?FREE` | `( a n -- d a' n' )` | F | a path for a new entry: the name is good and not there yet (-268), nor being written (-280) |
| `?H` | `( h -- h )` | F | an open file (else -281) |
| `?NAME` | `( a n -- a n )` | F | a name for a new entry: not empty, not . or .. (-16), up to 63 characters, else -19 |
| `?NOT-DIR` | `( row -- row )` | F | not a directory (else -269) |
| `?NOT-NEW` | `( d a n -- d a n )` | F | no file still being written has that name in d (else -280) |
| `?TR-FREE` | `( row -- )` | F | RMTREE: the entry can go: it is not open, and in a directory no file is being written (else -280) |
| `A-TEXT?` | `( row -- f )` | F | a file with text in it: the kind text, but no DOCX or PDF, or a program that is not in source blocks |
| `ABANDON` | `( h -- )` | F | an open file closed, what was written forgotten |
| `ALLOC` | `( n -- u )` | F | n blocks in a row in DATA, behind all that was given out; at the end of DATA the first gap that is large enough |
| `ANY-OPEN?` | `( -- f )` | F | some file is open |
| `BAYER` | `( -- a )` | F | 4 x 4 bytes, 0 .. 7 |
| `BE16` | `( a -- u )` | F | two bytes, the high one first, at any address |
| `BE32` | `( a -- u )` | F | four bytes, the high one first, at any address |
| `BEST-BOX` | `( n -- b\|0 )` | F | which of n boxes is to be cut |
| `BETWEEN` | `( a -- n )` | F | of the two samples at a, by W-POS |
| `BM-BITS` | `( -- a )` | F | BMP-HEAD: the bits of a pixel |
| `BM-DARK` | `( a n -- i )` | F | the darkest of the n colours at a |
| `BM-FILE` | `( -- a )` | F | BMP-HEAD: the open file |
| `BM-FIT` | `( -- )` | F | BM-SW, BM-SH: as it is, or made smaller to 640 x 480 |
| `BM-H` | `( -- a )` | F | BMP-HEAD: its height |
| `BM-HDR` | `( -- a )` | F | the first bytes of a BMP or WAV file |
| `BM-INDEX` | `( x -- i )` | F | pixel x of the row at BM-MEM: its number |
| `BM-LUT` | `( -- a )` | F | a pixel's number in the file: its colour's number |
| `BM-MEM` | `( -- a )` | F | the memory for a picture: a row, then the rest |
| `BM-N` | `( -- a )` | F | BM-PAL: how many colours it has |
| `BM-PAL` | `( -- )` | F | the file's palette, and BM-LUT |
| `BM-PAL!` | `( -- )` | F | the BM-N colours at BM-MEM (4 bytes each, blue first) into the palette, and BM-LUT |
| `BM-READ` | `( y -- )` | F | the file's row for row y of the screen, to BM-MEM |
| `BM-RGB` | `( a -- x )` | F | blue, green, red at a as a colour of PAL! |
| `BM-ROW` | `( -- a )` | F | BMP-HEAD: the bytes of a row |
| `BM-SH` | `( -- a )` | F | the height it is shown with |
| `BM-SW` | `( -- a )` | F | the width it is shown with |
| `BM-W` | `( -- a )` | F | BMP-HEAD: the picture's width |
| `BM-Y` | `( i -- y )` | F | the rows of the screen in the order of the file: the one read i-th (backwards, each buffer of the file is read twice) |
| `BMP-HEAD` | `( h -- )` | F | an open BMP file: BM-W, BM-H, ... from its header; one that SHOW cannot read (packed, no BMP): THROW -273 |
| `BOX` | `( n -- a )` | F | box n |
| `BOX-COLOUR` | `( n -- )` | F | box n: colour n + 1 of the palette, and T-LUT |
| `BOXES` | `( -- a )` | F | MAKE-BOXES: 32 bytes a box: from and to (red, green, blue), how many pixels, that times its longest side |
| `BY-MASK` | `( x m -- u )` | F | the bits of m of x, the highest one bit 7 |
| `C-BASE` | `( -- a )` | F | COW: the file's block it copies from |
| `C-H` | `( -- a )` | F | COW: the open file |
| `C-LOWER` | `( c -- c' )` | F | a capital A .. Z as a small letter |
| `C-MOVE` | `( -- )` | F | COW: the blocks from C-BASE on into the new row |
| `C-ROW` | `( -- a )` | F | COW: the new row, until it is the open file's |
| `CAPACITY` | `( n row -- )` | F | the file has room for n blocks |
| `CHECKPOINT` | `( -- )` | F | all records again, so MOUNT begins here. Until its last block is written the one before counts |
| `CK-BACK` | `( c -- c' )` | F | where the checkpoint before that at c begins: the block before c says it (-1: none) |
| `CK-END` | `( c -- q )` | F | a damaged checkpoint's last block: its type says so, or changes follow: then the (first) damaged one |
| `CK-GOOD` | `( c -- c' )` | F | the last undamaged checkpoint, from c back (-1: none) |
| `CK-OK?` | `( c -- f )` | F | the checkpoint that begins with block c is there, undamaged, up to its last block |
| `CLASH` | `( u n -- u' )` | F | of the files with blocks in u .. u + n - 1 one: the block behind it (0: they are free) |
| `CN!` | `( a n -- )` | F | a name into CN$ (the table may move: NEW-ROW) |
| `CN$` | `( -- a )` | F | CP: the name of the entry being copied (counted) |
| `COMMIT` | `( -- )` | F | the records in LOG-BUF onto the card: from now on it is so; a checkpoint when the log since the last has grown long, or MOUNT found damaged blocks in it |
| `COW` | `( h -- )` | F | before the first change of a file that is there: its bytes, or its end, into a new row of blocks; the old ones are the file until the new ones are complete (CLOSE-FILE). An error: the new ones are free |
| `COW?` | `( h -- b f )` | F | before a write at H-POS: f: COW has to copy the file from its block b on. Only its end is new so far: all of it, when it is written before that, or has got many pieces |
| `CP-ADD` | `( row -- )` | F | CP-BLKS: a file more |
| `CP-ALL` | `( d1 d2 -- )` | F | all that is in directory d1 also in d2 |
| `CP-BLKS` | `( -- a )` | F | CP: how many blocks the copy of a directory needs |
| `CP-I` | `( -- a )` | F | CP: which file it is at |
| `CP-N` | `( -- a )` | F | CP: of how many |
| `CP-NEXT` | `( -- )` | F | CP: the next file is begun |
| `CP-ONE` | `( d row -- )` | F | the file also in directory d |
| `CP-SHOW` | `( -- a )` | F | CP of a directory: its word ( i n -- ) is run before each file, file i of n; 2DROP: nothing is shown |
| `CP-SUB` | `( d -- row )` | F | a new directory named CN$ in directory d |
| `CUT-BOX` | `( b b' -- )` | F | box b in two, the upper part is b' |
| `CUT5` | `( u -- u' )` | F | 8 bits to 5 |
| `CWD` | `( -- a )` | F | the current directory's row |
| `CWD-OUT` | `( d -- )` | F | the current directory is not in d, nor d itself |
| `D-HI` | `( -- a )` | F | the block behind it |
| `D-LO` | `( -- a )` | F | the range DATA: its first block |
| `DEL-ROW` | `( row -- )` | F | the file away: into LOG-BUF, with its pieces if they fit (UNDELETE needs them all in one block); its rows free |
| `DIR-UP` | `( d -- d' )` | F | the directory above (the root: the root) |
| `DIR?` | `( row -- f )` | F | a directory |
| `DL#` | `( -- a )` | F | SORTED: how many are in it |
| `DL-AT` | `( -- a )` | F | SORTED: its list of rows (ALLOCATEd; 0: none) |
| `DL-FROM` | `( -- a )` | F | SORTED: the first one of this kind |
| `E` | `( row -- e )` | F | a row's record; its address until the next NEW-ROW |
| `E-COUNT` | `( e -- a )` | F | how many blocks in a row |
| `E-FIRST` | `( e -- a )` | F | its first block |
| `E-FORMAT` | `( e -- a )` | F | its format (a byte) |
| `E-H` | `( e -- a )` | F | the second one: a picture's height, a sound's channels: 2 stereo, else mono |
| `E-KIND` | `( e -- a )` | F | its kind (a byte; 255: a piece of a file) |
| `E-LEN` | `( e -- a )` | F | its length in bytes |
| `E-MORE` | `( e -- a )` | F | how many pieces the file has besides the first |
| `E-NAME` | `( e -- a n )` | F | its name, up to 63 characters |
| `E-NAME!` | `( a n e -- )` | F | the name of record e |
| `E-OFF` | `( e -- a )` | F | a piece: the block of the file it begins with |
| `E-ROW` | `( e -- a )` | F | in the log: the row it has in memory |
| `E-SER` | `( e -- a )` | F | a record's serial number: no other file ever has it |
| `E-STATE` | `( e -- a )` | F | a byte: 0 free (in the log: deleted), 1 a file or a directory, 2 being written, not in the log yet |
| `E-TIME` | `( e -- a )` | F | when it was written: seconds since 2020-01-01 |
| `E-UP` | `( e -- a )` | F | the directory it is in (its row; a piece: its file) |
| `E-W` | `( e -- a )` | F | the first cell for its kind: a picture's width, a sound's samples a second |
| `EMPTY-RUN` | `( k -- s )` | F | k empty 4 MB in a row, by SEG-T: the first one's number (-1: none) |
| `EMPTY?` | `( d -- f )` | F | the directory has no entries, none being written |
| `ENTER` | `( d a n -- row )` | F | a new row for an entry named a n in directory d, its serial number, the time; state 0 still |
| `ERASE-FREE` | `( n -- )` | F | of the first n 4 MB of DATA those without a file erased: the card can prepare them for the next write |
| `EX@` | `( a n -- x )` | F | a number of n bytes (2, 4) in the camera's notes |
| `EXT` | `( a n -- a' n' )` | F | a name's extension: what is after its last . (n' 0: none) |
| `EXT>KIND` | `( a n -- kind format )` | F | the kind and the format of a file name, by its extension in FORMATS; one that is not there: binary, not known (21 0) |
| `FF!` | `( a n -- )` | F | the text to look for (none: -16) |
| `FF-A` | `( -- a )` | F | FOUND: the text looked for |
| `FF-IN` | `( a n -- a'\|0 )` | F | the text's first place in a n, small letters as large ones |
| `FF-LIST` | `( xt -- a n )` | F | the rows of all files and directories of the card for which xt ( row -- f ) is true, by name. UNSORT when done |
| `FF-N` | `( -- a )` | F | FOUND: its length |
| `FIND` | `( a n -- row )` | F | the entry of a path (none: -266) |
| `FIND-NAME` | `( a n d -- row \| 0 )` | F | the entry named a n in directory d |
| `FIRST-FIT` | `( n lo hi -- u )` | F | the first n free blocks in a row in lo .. hi - 1 (none: -271) |
| `FIT` | `( n -- u )` | F | DATA was given out up to its end: 4 MB without a file (more in a row for a large one), the rest for small files; if there are none, a gap |
| `FIT-AT` | `( -- a )` | F | GAP: where the last search ended |
| `FMT,` | `( kind format "name" -- )` | F | a record of FORMATS: the kind, the format, the name (a file's extension, up to 5 characters) |
| `FORMAT-NAME` | `( kind format -- a n )` | F | the name of a format: - for 0, ? for one that is not in FORMATS |
| `FORMATS` | `( -- a )` | F | the kinds and formats: 8 bytes each (FMT,), up to a kind of 255. The first name of a format is the one DIR shows. |
| `FOUND` | `( a n -- a2 n2 )` | F | the rows of those with the text a n in their names (no text: -16). UNSORT when done |
| `FOUND-IN` | `( a n -- a2 n2 )` | F | the rows of the text files with the text a n in them, by name (no text: -16). UNSORT when done |
| `FREE-BLKS` | `( -- n )` | F | the blocks of DATA no file has, wherever they are |
| `FREE-PIECES` | `( file -- )` | F | the rows of a file's pieces free |
| `FREE-ROW` | `( row -- )` | F | the row is free |
| `FS-BAD` | `( -- a )` | F | MOUNT: the damaged blocks it left out |
| `FS-FREE` | `( -- a )` | F | NEW-ROW: no free row before this one |
| `FS-LOST` | `( -- a )` | F | so many damaged blocks of the log may have held changes: files may be missing, so CLEAN refuses (0 FS-LOST !: it may). Each block of the log has it |
| `FS-MAX` | `( -- a )` | F | how many rows there is room for |
| `FS-ROWS` | `( -- a )` | F | the rows in use: 0 .. FS-ROWS - 1 (some are free) |
| `FS-SER` | `( -- a )` | F | the highest serial number so far |
| `FS-TAB` | `( -- a )` | F | the table's address (0: not mounted) |
| `GAP` | `( n -- u )` | F | the first gap of n blocks from FIT-AT on, then from the start of DATA on (none: -271) |
| `GET-BYTES` | `( a -- r g b )` | F | 24 bits, or 32 without masks |
| `GET-MASKS` | `( a -- r g b )` | F | any other pixel |
| `GETC` | `( h -- c )` | F | the next byte (-1: the end) |
| `GF-H` | `( -- a )` | F | GET-FILE, FILE-CRC: the open file |
| `GF-PUT` | `( a n -- )` | F | GET-FILE: a piece into the file |
| `GIVE-BACK` | `( end end' -- )` | F | blocks given out up to end are needed only up to end': they are free again when nothing came behind them |
| `GONE` | `( row -- )` | F | the entry away |
| `GROW` | `( row -- )` | F | 4 MB more for the file: right behind it if nothing is there, else a new piece |
| `H-BASE` | `( h -- a )` | F | not 0: only the file's blocks from this one on are new, in H-ROW; those before it are H-OLD's and stay where they are |
| `H-BUF` | `( h -- a )` | F | its buffer of 32 KB (the FORTH heap) |
| `H-COMMIT` | `( h -- )` | F | what was written is the file from now on |
| `H-DIRTY` | `( h -- a )` | F | they were changed |
| `H-FLUSH` | `( h -- )` | F | its buffer to the card, if it was changed |
| `H-FREE` | `( h -- )` | F | no longer open, its buffer free |
| `H-IN` | `( h -- a )` | F | IN-PLACE: written over where it is |
| `H-LEN` | `( h -- a )` | F | the file's length now |
| `H-LOAD` | `( w h -- )` | F | the file's 32 KB number w in its buffer |
| `H-MODE` | `( h -- a )` | F | 0 free, 1 read, 2 write, 3 both |
| `H-NEW` | `( h -- a )` | F | CLOSE-FILE has something to write into the log |
| `H-OLD` | `( h -- a )` | F | the row of the file it takes the place of when it is closed (-1: none) |
| `H-PART` | `( fb n h -- fb' n' row )` | F | of its n blocks from fb on those in one row: blocks fb' .. of that row |
| `H-POS` | `( h -- a )` | F | where the next byte is read or written |
| `H-ROW` | `( h -- a )` | F | its row in the table |
| `H-TAB` | `( -- a )` | F | the open files |
| `H-WIN` | `( h -- a )` | F | which 32 KB of the file are in it (-1: none) |
| `H-XFER` | `( a fb n h wr -- )` | F | XFER for an open file |
| `HERE-DIR` | `( -- d )` | F | the current directory |
| `HI-AT` | `( -- a )` | F | DATA: behind the last block given out |
| `IMPORT` | `( u up -- )` | F | the entries of the old directory block u, and of the directories below it, into the table, in directory up |
| `IN-BLOCKS?` | `( e -- u f )` | F | its first block, whether it is a source block; else the file is a text |
| `IN-BUF` | `( u h -- off k )` | F | k of u bytes from the position on are in the buffer, from its byte off (it is loaded) |
| `IN-DATA?` | `( e -- f )` | F | its blocks are in DATA |
| `IN-IT?` | `( row -- f )` | F | a text with FF!'s text in it. One that cannot be read has not (a Ctrl-C ends the search) |
| `IN-USE?` | `( row m -- f )` | F | an open file has it, one whose H-MODE has a bit of m |
| `INC-LINES` | `( buf -- )` | F | the lines of the file whose fileid is at buf |
| `J-BUF` | `( -- a )` | F | JPEG-HEAD: the first bytes of the camera's notes |
| `J-EXIF` | `( n -- )` | F | J-TURN from a segment of n bytes, if it is Exif |
| `J-KIND` | `( -- a )` | F | JPEG-HEAD: the mark of its size: $C0 $C1 baseline, $C2 progressive |
| `J-SEG` | `( at -- at' m n )` | F | the JPEG file's segment that begins at: its mark m, its n bytes, which are read next; at' is where it ends |
| `J-TURN` | `( -- a )` | F | JPEG-HEAD: how the camera held it (Exif), 1 .. 8 |
| `JPEG-HEAD` | `( h -- )` | F | an open JPEG file: BM-W, BM-H as it is shown, BM-BITS, J-KIND, J-TURN; its size's segment is in BM-HDR; no JPEG: THROW -273 |
| `KIND-NAME` | `( kind -- a n )` | F | the name of a kind |
| `LAST-PIECE` | `( row -- row' )` | F | the file's last piece (one piece: itself) |
| `LE16` | `( a -- u )` | F | two bytes, the low one first, at any address |
| `LE32` | `( a -- x )` | F | four bytes, the low one first, at any address |
| `LIVE?` | `( row -- f )` | F | a file or a directory, or a piece of a file |
| `LOG#` | `( -- a )` | F | the records in LOG-BUF |
| `LOG-AT` | `( i -- q )` | F | the number of the block at place i (-1: none) |
| `LOG-BUF` | `( -- a )` | F | a block of the log: +0 its magic number, +4 LOG-ID, +8 its number, +12 its type (1 changes, 2 a checkpoint goes on, 3 its last block, 4 CLEAN was here), +16 LOG-CK, +20 the records in it, +24 the time, +28 the CRC (0 while it is made), +32 HI-AT, +36 FS-LOST; from +64 on 31 records |
| `LOG-CK` | `( -- a )` | F | the number of the last checkpoint's first block |
| `LOG-CRC` | `( -- u )` | F | the CRC of LOG-BUF |
| `LOG-GET` | `( q -- f )` | F | block q into LOG-BUF; f: it is there, undamaged |
| `LOG-HEAD` | `( -- q )` | F | the number of the last block (-1: no log). In this round of the log the numbers go up from place 0; behind the last are older ones or none: half the distance each time |
| `LOG-ID` | `( -- a )` | F | the log's number, as in block 0 |
| `LOG-IN` | `( lba -- f )` | F | a block of the log into LOG-BUF, tried 3 times. False: the card cannot read it, but it can read block 0; not that either: it is the card (-33) |
| `LOG-LBA` | `( q -- lba )` | F | where block q is on the card |
| `LOG-LO` | `( -- a )` | F | the log's first block |
| `LOG-LOAD` | `( -- )` | F | the table from the log |
| `LOG-MAGIC` | `( -- x )` | F | a log block's first cell |
| `LOG-N` | `( -- a )` | F | how many blocks it has |
| `LOG-R` | `( i -- r )` | F | record i of LOG-BUF |
| `LOG-REC` | `( row state -- )` | F | the row's record into LOG-BUF (a full one is written first) |
| `LOG-SEQ` | `( -- a )` | F | the number of the last block written (-1: none) |
| `LOG-WRITE` | `( type -- )` | F | LOG-BUF, the next block of the log. An error: UNMOUNT, so the table is again what the card has |
| `LONGER` | `( n h -- )` | F | the open file has n bytes: 0 behind its end (no room: -271; then it is as long as before) |
| `LS-COL` | `( -- a )` | F | LS: the column the next name begins at |
| `MAKE-BOXES` | `( -- n )` | F | the boxes for the colours in T-HIST |
| `MAP` | `( fb row -- u n )` | F | where block fb of the file is (n 0: nowhere) |
| `MARG` | `( -- a )` | F | SCAN-BOX: the pixels by their red, green, blue |
| `MEAN` | `( c -- u )` | F | after SCAN-BOX: the mean of red, green, blue (c 0 .. 2), 0 .. 255 |
| `MOUNT` | `( -- )` | F | the table from the card, if it is not there yet: every word for files begins with it |
| `MOVE-FILE` | `( buf row -- )` | F | the file's blocks to a new place, through a buffer of 256 KB; the old ones count until all are there |
| `NAME<` | `( a1 n1 a2 n2 -- f )` | F | the first name comes before the second: by the alphabet, small letters as large ones; equal: 0 |
| `NAME=` | `( a1 n1 a2 n2 -- f )` | F | the two names are the same (case-insensitive) |
| `NAMED?` | `( row -- f )` | F | the text is in its name |
| `NBLK` | `( len -- n )` | F | the blocks for so many bytes |
| `NEED-MP3` | `( -- xt )` | F | MP3-PLAY; the decoder (5200 ..) LOADed if needed |
| `NEED-SCHEME` | `( -- )` | F | the Scheme's words (blocks 5002 ..), once |
| `NEEDED` | `( a n u -- xt )` | F | the FORTH word a n; when it is not there, block u is LOADed first |
| `NEW-H` | `( mode -- h )` | F | an open file more, not of any row yet (all in use: -281) |
| `NEW-IN` | `( a n d -- f )` | F | a file still being written, in directory d, is named a n (n -1: has any name) |
| `NEW-PIECE` | `( row off -- )` | F | one more piece for the file, from its block off on: 4 MB |
| `NEW-ROW` | `( -- row )` | F | a free row, all 0; it is in use when its state is not 0 |
| `NEW-SER` | `( -- u )` | F | a new serial number |
| `NEXT-IN` | `( row d -- row' )` | F | the next entry of directory d behind row (0: from the first on; row' 0: no more) |
| `NL` | `( -- a )` | F | a LF |
| `NO-BREAK` | `( .. xt -- .. )` | F | xt run; a Ctrl-C waits until it is done: for what must not stop between the table, LOG-BUF and the card |
| `NO-GAP` | `( -- a )` | F | CLEAN: FIT gives no gaps (-271) |
| `OVERLAP?` | `( r -- f )` | F | a record of the log has blocks of U-ONE's, and is not itself |
| `P-DIR` | `( -- a )` | F | PATH: the directory reached so far |
| `PATH` | `( a n -- d a' n' )` | F | a path: the directory its last name is in, and that name (no path: -16) |
| `PIC-A` | `( w h -- a )` | F | where the picture's first pixel goes |
| `PIECE-AT` | `( b row -- off )` | F | the piece with the file's block b: the first block it has of the file |
| `PIECE?` | `( row file -- f )` | F | the row is a piece of that file |
| `PLAY-PCM` | `( st h -- )` | F | a sound of the flo32's own format; st: stereo |
| `PLAY-WAV` | `( h -- )` | F | the sound of an open WAV file into the ring |
| `PNG-HEAD` | `( h -- )` | F | an open PNG file: BM-W, BM-H, BM-BITS (of a pixel) and BM-ROW from its header, which is in BM-HDR; no PNG: THROW -273 |
| `PNG-KINDS` | `( -- a )` | F | 2 bytes for each kind of PNG, 0 .. 6: the samples of a pixel, the bits a sample can have (added up) |
| `PRUNE` | `( -- )` | F | pieces without their file away (power was lost while it was closed) |
| `REPAIR` | `( -- )` | F | a block was damaged. In the last checkpoint: the table from the one before and all changes since, nothing is missing. Elsewhere it may have been a change: FS-LOST |
| `REPLAY` | `( q1 q2 -- )` | F | the log's blocks q1 .. q2 into the table |
| `REPLAY-REC` | `( r -- )` | F | a record of the log into the table |
| `ROOM` | `( row -- n )` | F | how many blocks the file has |
| `ROOM-FOR` | `( n -- )` | F | the table at least n rows (free ones all 0) |
| `ROOT-DIR` | `( -- d )` | F | the root directory |
| `ROOT-ROW` | `( -- )` | F | row 0: the root directory |
| `S-LAST` | `( u -- u' )` | F | the last block of the program from source block u: the chain of its next blocks (forward only), their shadow blocks counted; one that is not a source block: -259 |
| `S-NAME` | `( -- a )` | F | ADD-SOURCE: the entry's name, from the title |
| `S16` | `( x -- n )` | F | the low 16 bits of x, signed |
| `SAVE-ROW` | `( row -- )` | F | the row is a file or a directory, as it is now |
| `SCAN+` | `( b -- )` | F | MARG + the pixels of box b |
| `SCAN-BOX` | `( b -- )` | F | MARG for box b |
| `SD-IO!` | `( a u n -- )` | F | n blocks from u on, read or written (X-WR) |
| `SEEK-C` | `( a end c1 c2 -- a' )` | F | from a on the first byte that is c1 or c2 (none: end). Four bytes at a time: x - $01010101 and not x has a bit of $80808080 when a byte of x is 0 |
| `SEG+` | `( e -- )` | F | a file's blocks counted in SEG-T |
| `SEG-COUNT` | `( -- )` | F | SEG-T made: SEGS cells (FREE it) |
| `SEG-N` | `( -- a )` | F | how many cells it has |
| `SEG-T` | `( -- a )` | F | a cell for each 4 MB of DATA, the blocks in use |
| `SEGS` | `( -- n )` | F | how many 4 MB of DATA were given out so far |
| `SHORTER` | `( n h -- )` | F | the open file has only its first n bytes |
| `SHOW-BMP` | `( h -- )` | F | the picture of an open BMP file |
| `SHOW-BOXES` | `( -- )` | F | a palette for the colours in T-HIST, then the picture in T-PIX drawn (PNG pictures too) |
| `SHOW-FIRST` | `( -- a )` | F | an xt that SHOW runs before it draws, the picture in the middle of the screen; 0: at the top left |
| `SHOW-INDEX` | `( -- )` | F | a picture with a palette |
| `SHOW-JPEG` | `( h -- )` | F | the picture of an open JPEG file; the decoder (blocks 5370 ..) is LOADed if needed |
| `SHOW-PIX` | `( w h fileid -- )` | F | a picture of the flo32's own format |
| `SHOW-PNG` | `( h -- )` | F | the picture of an open PNG file; the decoder (blocks 5350 ..) is LOADed if needed |
| `SHOW-TRUE` | `( -- )` | F | a picture of 16 bits a pixel or more |
| `SIDE` | `( b -- n c )` | F | its longest side (0: one colour), which (0 .. 2) |
| `SLASH` | `( a n -- i )` | F | where the first / is in a n (-1: none) |
| `SM-AT` | `( -- a )` | F | small files: the next free block of their 4 MB |
| `SM-END` | `( -- a )` | F | and its end |
| `SM-REST` | `( -- )` | F | what is free of the last 4 MB is for small files |
| `SORT-IN` | `( row a n -- )` | F | entry row into the n rows at a, sorted by name, at its place; there must be room for one more |
| `SORT-KIND` | `( d f -- )` | F | SORTED: the directories (f -1) in directory d into the list, or the others (0) |
| `SORTED` | `( d -- a n )` | F | the n rows of the entries in directory d: its directories, then the others, each by name. UNSORT when done |
| `SPARSE?` | `( row -- f )` | F | a small file in 4 MB that are less than half in use; the last 4 MB: never |
| `STEP` | `( a n d -- d' )` | F | from directory d to the one named a n in it: .. the one above, . or nothing d itself (no such directory: -266) |
| `STOP?` | `( -- f )` | F | a key or a click ends the sound |
| `STOPPED` | `( -- a )` | F | STOP?: it was TRUE |
| `T-ADD` | `( -- a )` | F | CUT5: what is added |
| `T-BASE` | `( -- a )` | F | TAIL-IN: the file's block that begins with |
| `T-CUT` | `( row -- )` | F | a piece of the old file: what is before the new end stays of it, all in LOG-BUF |
| `T-DRAW` | `( pix lut a w h -- )` | F | w x h cells at pix, each a number in the bytes at lut, to the screen from a on |
| `T-FORM` | `( -- )` | F | T-GET, T-MASKS from the header |
| `T-GET` | `( -- a )` | F | an xt ( a -- r g b ), 0 .. 255 each |
| `T-HIST` | `( -- a )` | F | how many pixels each of the 32768 colours has |
| `T-LUT` | `( -- a )` | F | a byte for each of them: the number in the palette |
| `T-MASKS` | `( -- a )` | F | 16, 32 bits: the masks of red, green, blue |
| `T-NEW` | `( -- a )` | F | TAIL-IN: the row with its new end |
| `T-OLD` | `( -- a )` | F | TAIL-IN: the file's row |
| `T-PIECE` | `( row -- )` | F | a row of the new end: a piece of the file now |
| `T-PIX` | `( -- a )` | F | the pixels shown, a cell each: such a colour |
| `T-ROW` | `( y -- )` | F | a row: into T-PIX, counted in T-HIST |
| `T-XS` | `( -- a )` | F | for each column shown: where its pixel is in the row |
| `TAB-NEW` | `( -- )` | F | the table empty: only the root |
| `TAIL-AT` | `( h -- b )` | F | the file is to be written at H-POS: copied from its block b on (8 blocks are a buffer). 0: all of it, when it is not near the end, or the file is small; or so many pieces end there that they do not fit into one block of the log |
| `TAIL-IN` | `( h -- )` | F | the new end is the file's from now on. All of it is one block of the log: TAIL-AT and COW? see to that |
| `TIDY` | `( -- )` | F | (TIDY) with its table and buffer; it ends without an error when there is no empty 4 MB to move files to |
| `TIGHT` | `( b -- )` | F | its limits up to its outer pixels, their number, and that times its longest side |
| `TOP-FILE` | `( -- u )` | F | behind the last block of a file in DATA |
| `TR-COUNT` | `( row -- )` | F | TREE-FILES: one more, when it is a file |
| `TR-DEL` | `( row -- )` | F | the entry away, up to 30 of them in a block of the log |
| `TR-N` | `( -- a )` | F | TREE-FILES: how many so far |
| `TREE` | `( d xt -- )` | F | xt ( row -- ) for all that is in directory d and in the directories in it, a directory after what is in it |
| `TREE-FILES` | `( d -- n )` | F | how many files RMTREE would delete |
| `TRIM` | `( row n -- )` | F | the file (still being written) needs only n blocks |
| `TX-1` | `( a n l -- )` | F | IN-IT?: one more |
| `TX-BOL` | `( a -- a' )` | F | where a's line begins |
| `TX-BUF` | `( -- a )` | F | TX-DO: its buffer of 64 KB |
| `TX-DO` | `( row xt -- )` | F | xt ( a n l -- ) for each line of that file with FF!'s text: the line a n, its number l |
| `TX-L` | `( -- a )` | F | TX-DO: the number of the line, from 1 |
| `TX-LFS` | `( a end -- )` | F | TX-L: the ends of lines from a to before end |
| `TX-LINE` | `( a n l -- )` | F | FIND-TEXT: a line, up to 72 characters from a little before the text on, control characters as spaces |
| `TX-N` | `( -- a )` | F | IN-IT?: how many lines have the text |
| `TX-READ` | `( h -- )` | F | the whole open file, up to 64 KB of lines at a time |
| `TX-SPAN` | `( a end -- )` | F | the lines there: TX-XT for those with the text |
| `TX-XT` | `( -- a )` | F | TX-DO: what it does with a line |
| `U-ALL?` | `( -- f )` | F | U-WHOLE? for U-REC and for all its pieces |
| `U-FIND` | `( d a n -- f )` | F | the last deleted file named a n in directory d into U-REC: back through the log, as far as the last CLEAN, 4096 blocks at most |
| `U-ONE` | `( -- a )` | F | UNDELETE: it, or one of its pieces |
| `U-PIECE?` | `( r -- f )` | F | a record of the log is a piece of U-REC |
| `U-Q` | `( -- a )` | F | UNDELETE: the log's block it is in |
| `U-REC` | `( -- a )` | F | UNDELETE: the record found |
| `U-ROW` | `( -- a )` | F | UNDELETE: the file's new row |
| `U-WHOLE?` | `( -- f )` | F | no file has been written over U-ONE's blocks since |
| `UNMOUNT` | `( -- )` | F | the table's memory free; the next file word reads the log again (also after an error of the card). Open files are lost |
| `UNSORT` | `( -- )` | F | SORTED's list away |
| `UP4M` | `( u -- u' )` | F | up to a whole 4 MB (1024 blocks) |
| `UPC` | `( c -- c' )` | F | a small letter a .. z as a capital |
| `VOL` | `( -- a )` | F | the volume block, block 0 (not a volume: -262) |
| `W-AT` | `( -- a )` | F | W-NEXT: the next sample in them |
| `W-BITS` | `( -- a )` | F | WAV-HEAD: the bits of a sample |
| `W-CH` | `( -- a )` | F | WAV-HEAD: the channels |
| `W-END` | `( -- a )` | F | and behind the last |
| `W-FMT` | `( -- )` | F | the chunk "fmt " at BM-HDR + 8 |
| `W-FRAME` | `( -- a )` | F | WAV-HEAD: the bytes of a sample of all channels |
| `W-L` | `( -- a )` | F | the left sample before, this one; the right ones |
| `W-LEFT` | `( -- a )` | F | WAV-HEAD: the bytes of the sound (PLAY: still to come) |
| `W-MEM` | `( -- a )` | F | the ring (64 KB), then the file's bytes (16 KB) |
| `W-NEXT` | `( h -- f )` | F | the next sample into W-L; 0: the end |
| `W-POS` | `( -- a )` | F | between the two samples, 0 .. 65535 |
| `W-RATE` | `( -- a )` | F | WAV-HEAD: the samples a second |
| `W-SAMPLE` | `( a -- n )` | F | a sample, as 16 bits |
| `W-STEP` | `( -- a )` | F | how far on for each sample played |
| `WAV-HEAD` | `( h -- )` | F | an open WAV file: W-CH, W-RATE, ... and the file at the sound's first byte; one that PLAY cannot play: THROW -273 |
| `WHOLE` | `( a u h -- a u n )` | F | n blocks can go straight from the card to a or back, not through the buffer: 32 KB or more, from a whole block |
| `X-H` | `( -- a )` | F | H-XFER: the open file |
| `X-ROW` | `( -- a )` | F | XFER: the file's row |
| `X-WR` | `( -- a )` | F | XFER: writing |
| `XFER` | `( a fb n row wr -- )` | F | n blocks of a file from its block fb on, to a or (wr) from a: as few and as long commands as there are pieces, up to 1 MB each |
| `ZIP-SHOW` | `( -- a )` | F | ZIP-UNPACK: an xt that is told of each entry ( e x -- ); 0: they are listed |

## ROOT

11 words.

| word | stack | flags | description |
|---|---|---|---|
| `ALSO` | `( -- )` | F | the first of the search order twice (the next vocabulary replaces one) |
| `DEFINITIONS` | `( -- )` | F | new definitions go into the first word list of the search order |
| `FORTH` | `( -- )` | F | the FORTH word list in place of the first of the search order |
| `FORTH-WORDLIST` | `( -- wid )` |  | The FORTH word list: the kernel's words and the rest of the system. |
| `GET-ORDER` | `( -- widn .. wid1 n )` | F | the search order, wid1 searched first (ROOT, always searched after it, is not in it) |
| `ONLY` | `( -- )` | F | the search order the minimum: FORTH, then COMPUTER |
| `ORDER` | `( -- )` | F | the search order (searched first on the left, ROOT always last) and where definitions go |
| `PREVIOUS` | `( -- )` | F | the first of the search order out (not the last one: -50) |
| `ROOT-WORDLIST` | `( -- wid )` |  | The word list ROOT: the search order's words (FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER WORDS ...); (FIND) always searches it after the search order. |
| `SET-ORDER` | `( widn .. wid1 n -- )` | F | the search order wid1 .. widn (n -1: the minimum, FORTH COMPUTER; more than 8: search-order overflow, -49) |
| `WORDS` | `( -- )` |  | List the words of the first word list of the search order. |

## SYSTEM

45 words.

| word | stack | flags | description |
|---|---|---|---|
| `#ORDER` | `( -- a )` |  | User variable: how many word lists of CONTEXT are searched (1 .. 8). |
| `(ALLOCATE)` | `( u -- a ior )` | F | ALLOCATE's work: the first free block that is large enough |
| `(CONS-HLIM)` | `( -- x )` | F | the CONS heap's limit HLIM: the last L at which CONS allocates |
| `(CONS-L)` | `( -- x )` | F | the CONS heap's pointer L: the next cell + 1 (tagged) |
| `(FORGET)` | `( a -- )` | F | everything compiled from address a on forgotten, HERE is a again: the words (in all vocabularies), the vocabularies, the tasks (KILL), GUI-XT, the entries in SRC-LOG; the search order ONLY FORTH DEFINITIONS when it had one of them. What older words or the hardware know of it is the caller's to undo ((QUIET)); its memory in the FORTH heap stays taken. Only for OPERATOR |
| `(HEAP-BIG)` | `( -- a )` | F | Variable: HEAP-STATS finds the largest free block there |
| `(HEAP-FREE!)` | `( a -- ior )` | F | FREE's work: the block free, joined with its neighbours |
| `(HEAP-FREE)` | `( -- a )` | F | Variable: HEAP-STATS counts the bytes free there |
| `(HEAP-N)` | `( -- a )` | F | Variable: HEAP-STATS counts the blocks in use there |
| `(HEAP-USED)` | `( -- a )` | F | Variable: HEAP-STATS counts the bytes in use there |
| `(QUIET)` | `( -- )` | F | what a program can leave running, as COLD has it: the sound, timer 1 and the sprites off, 'KEY and 'EMIT, the keys' repeat and the break key |
| `(RESIZE)` | `( a u -- a' ior )` | F | RESIZE's work |
| `(TRIM)` | `( a wid -- )` | F | the word list without its words from address a on |
| `/PIECE` | `( -- u )` | F | SERIAL-GET: the bytes of a piece |
| `CONTEXT` | `( -- a )` |  | User variable: the search order, 8 cells; CONTEXT @ is searched first (GET-ORDER, SET-ORDER). |
| `CURRENT` | `( -- a )` |  | User variable: the word list new definitions go into (GET-CURRENT, SET-CURRENT). |
| `DICT-LIMIT!` | `( a -- )` |  | Move the end of the dictionary and the start of the FORTH heap (ALLOCATE) to a: on a 16-byte line, HERE .. LISP-HEAP @ (else THROW -24); only while the FORTH heap is empty (else THROW -279). The Lisp heap stays. COLD sets the build's split back ($200000). |
| `FORTH-HEAP` | `( -- a )` |  | Variable: the FORTH heap's start (DICT-LIMIT! moves it); it ends at LISP-HEAP @. |
| `HEAP-BYTES` | `( u -- n )` | F | a block's size for u bytes of data (0: too large) |
| `HEAP-FIND` | `( a -- prev b true \| false )` | F | the block whose data is at a, and the block before it (0: none); false when a is no block's data or the heap is damaged |
| `HEAP-HI` | `( -- a )` | F | the FORTH heap's end (LISP-HEAP) |
| `HEAP-JOIN` | `( b -- )` | F | free block b and the block after it, when that is free too: one |
| `HEAP-LO` | `( -- a )` | F | the FORTH heap's start: its first block |
| `HEAP-MAGIC` | `( -- x )` | F | the second cell of every header of the FORTH heap |
| `HEAP-NEXT` | `( b -- b' )` | F | the block after b |
| `HEAP-OK?` | `( b -- f )` | F | block b's header is whole: the magic, a size of 16 or more |
| `HEAP-ROOM` | `( b -- u )` | F | block b's size, with the block after it when that is free |
| `HEAP-SIZE` | `( b -- u )` | F | the size of block b, its header too |
| `HEAP-SPLIT` | `( b n -- )` | F | block b (n or more bytes) keeps n bytes, free; the rest after it becomes a free block (when it is 16 bytes or more) |
| `HEAP-USED?` | `( b -- f )` | F | block b is in use |
| `INLINE-MAX` | `( -- a )` |  | Variable: ; marks a colon word of at most so many bytes of code to be inlined: its callers get a copy of it, no call (15 at COLD, the most; 0: none). Only words with no call, no jump, no loop and nothing on the return stack. It counts for the words compiled from then on. |
| `LISP-HEAP` | `( -- a )` |  | Variable: the Lisp heap's start, the FORTH heap's end (LISP-LIMIT! moves it); it ends at $770000. |
| `LISP-LIMIT!` | `( a -- )` |  | Move the end of the FORTH heap and the start of the Lisp heap (CONS: L, HLIM; Scheme's two spaces, which take it in halves) to a: on a 16-byte line, FORTH-HEAP @ .. $770000 (else THROW -24); only while both heaps are empty (else THROW -279, -274): for the startup block. COLD sets the build's split back ($570000: 3.5 MB FORTH heap, 2 MB Lisp heap). |
| `SG-BUF` | `( -- a )` | F | SERIAL-GET: its memory, a piece's CRC-32 and the piece |
| `SG-DRAIN` | `( -- )` | F | SERIAL-GET: what still comes, away, until 5 ms without a byte (or two pieces: a line that never rests) |
| `SG-LEFT` | `( -- a )` | F | SERIAL-GET: the bytes still to come |
| `SG-PIECE` | `( n -- )` | F | SERIAL-GET: a piece of n bytes into SG-BUF, right |
| `SG-RUN` | `( -- )` | F | SERIAL-GET: all the pieces |
| `SG-SAY` | `( c -- )` | F | SERIAL-GET: a byte to the PC, without the output queue |
| `SG-SENT` | `( -- )` | F | SERIAL-GET: waits until the last byte is out |
| `SG-START` | `( -- )` | F | SERIAL-GET: tells the PC that the board is fast now, until it sends |
| `SG-XT` | `( -- a )` | F | SERIAL-GET: the word that takes a piece |
| `SRC-LOG` | `( -- a )` | F | which block was compiled where: the last entry's address, the end of the log, then up to 1024 entries of LOAD's: HERE, the block (0: none) |
| `UNCLOSED` | `( -- a )` |  | Two cells: how many IF and WHILE, then how many BEGIN, DO and FOR of the definition being compiled wait for their THEN, LOOP ...; : sets them to 0, ; wants them 0 (THROW -22), and a THEN, LOOP ... with none open is THROW -286. A word that compiles several AGAINs for one BEGIN corrects them. |
| `VOC-LINK` | `( -- a )` | F | the newest vocabulary's body (0: none); each body links to the one before |
