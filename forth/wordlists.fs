// wordlists.fs: the word lists and the search order (FORTH 2012), written in FORTH, part
// of the kernel. The kernel holds this text first (.incbin in forth.s), then asm.fs, then
// editor.fs; COLD compiles them (EVALUATE) before the banner, with the search order
// SYSTEM FORTH COMPUTER.
//
//   GET-CURRENT SET-CURRENT WORDLIST SEARCH-WORDLIST   word lists
//   GET-ORDER SET-ORDER FORTH ONLY ALSO PREVIOUS DEFINITIONS ORDER (in ROOT)
//   SYSTEM COMPUTER VOCABULARY .VOC VOC-LINK
//
// They come first: the assembler (asm.fs, the vocabulary ASSEMBLER) needs them, and
// editor.fs needs the assembler. Every word has a comment line in front of it,
// "// NAME ( stack ) what it does": tools/reference.py makes reference.md of them.

DECIMAL

// ================================================================ word lists
// A word list (wid) is 32 cells, one for each of its threads: the xt of the newest word
// in that thread, 0 for none. A name's thread is (length + first + last character) mod 32,
// so a search looks at few of the words (dictionary.md). The search order
// is CONTEXT (8 cells, CONTEXT @ searched first) and #ORDER, the definitions go into
// CURRENT. COLD makes it ONLY FORTH DEFINITIONS: FORTH COMPUTER. After the search
// order (FIND) always searches ROOT: the words to change the order (FORTH ONLY ALSO
// PREVIOUS DEFINITIONS ORDER ...) are in ROOT, so they are found whatever the order
// is. A vocabulary is a word list with a name: its body is the 32 cells, then VOC-LINK's
// link, then the name (for ORDER).

// GET-CURRENT ( -- wid ) the word list new definitions go into
: GET-CURRENT ( -- wid )  CURRENT @ ;
// SET-CURRENT ( wid -- ) new definitions go into the word list wid
: SET-CURRENT ( wid -- )  CURRENT ! ;
// WORDLIST ( -- wid ) a new word list, empty
: WORDLIST ( -- wid )  ALIGN HERE  32 0 DO 0 , LOOP ;
// (VOC) ( wid -- ) the word list wid in place of the first of the search order
: (VOC) ( wid -- )  CONTEXT !  #ORDER @ 0= IF 1 #ORDER ! THEN ;
// SYSTEM ( -- ) the word list SYSTEM (the system's variables) in place of the first of
// the search order
: SYSTEM ( -- )  SYSTEM-WORDLIST (VOC) ;
// COMPUTER ( -- ) the word list COMPUTER (the hardware's words) in place of the first
// of the search order
: COMPUTER ( -- )  COMPUTER-WORDLIST (VOC) ;
// SEARCH-WORDLIST ( a n wid -- 0 | xt 1 | xt -1 ) the word a n in word list wid only:
// 1 immediate, -1 not
: SEARCH-WORDLIST ( a n wid -- 0 | xt 1 | xt -1 )
    (SEARCH) IF 1 AND IF 1 ELSE -1 THEN ELSE 2DROP 0 THEN ;

ROOT-WORDLIST SET-CURRENT              // the search order's words into ROOT
// GET-ORDER ( -- widn .. wid1 n ) the search order, wid1 searched first (ROOT, always
// searched after it, is not in it)
: GET-ORDER ( -- widn .. wid1 n )
    #ORDER @ 0 ?DO  #ORDER @ I - 1- CELLS CONTEXT + @  LOOP  #ORDER @ ;
// SET-ORDER ( widn .. wid1 n -- ) the search order wid1 .. widn (n -1: the minimum,
// FORTH COMPUTER; more than 8: search-order overflow, -49)
: SET-ORDER ( widn .. wid1 n -- )
    DUP -1 = IF DROP COMPUTER-WORDLIST FORTH-WORDLIST 2 THEN
    DUP 8 > IF -49 THROW THEN
    DUP #ORDER !  0 ?DO I CELLS CONTEXT + ! LOOP ;
// FORTH ( -- ) the FORTH word list in place of the first of the search order
: FORTH ( -- )  FORTH-WORDLIST (VOC) ;
// ONLY ( -- ) the search order the minimum: FORTH, then COMPUTER
: ONLY ( -- )  -1 SET-ORDER ;
// ALSO ( -- ) the first of the search order twice (the next vocabulary replaces one)
: ALSO ( -- )  #ORDER @ 0= IF -50 THROW THEN  GET-ORDER OVER SWAP 1+ SET-ORDER ;
// PREVIOUS ( -- ) the first of the search order out (not the last one: -50)
: PREVIOUS ( -- )  #ORDER @ 2 < IF -50 THROW THEN  GET-ORDER NIP 1- SET-ORDER ;
// DEFINITIONS ( -- ) new definitions go into the first word list of the search order
: DEFINITIONS ( -- )  CONTEXT @ SET-CURRENT ;
FORTH-WORDLIST SET-CURRENT
SYSTEM-WORDLIST SET-CURRENT            // VOC-LINK into SYSTEM
// VOC-LINK ( -- a ) the newest vocabulary's body (0: none); each body links to the one
// before
VARIABLE VOC-LINK
FORTH-WORDLIST SET-CURRENT
// VOCABULARY ( "name" -- ) a vocabulary: name puts its word list in place of the first
// of the search order
: VOCABULARY ( "name" -- )
    >IN @ PARSE-NAME ROT >IN !  CREATE  ( a n: the name, for ORDER )
    WORDLIST  VOC-LINK @ ,  VOC-LINK !
    DUP C,  HERE OVER ALLOT SWAP MOVE  ALIGN
    DOES> (VOC) ;
// .VOC ( wid -- ) a word list's name (a vocabulary's, FORTH), else its address
: .VOC ( wid -- )
    DUP FORTH-WORDLIST = IF DROP ." FORTH " EXIT THEN
    DUP SYSTEM-WORDLIST = IF DROP ." SYSTEM " EXIT THEN
    DUP COMPUTER-WORDLIST = IF DROP ." COMPUTER " EXIT THEN
    DUP ROOT-WORDLIST = IF DROP ." ROOT " EXIT THEN
    VOC-LINK @
    BEGIN DUP WHILE
        2DUP = IF NIP 33 CELLS + COUNT TYPE SPACE EXIT THEN
        32 CELLS + @
    REPEAT
    DROP U. ;
ROOT-WORDLIST SET-CURRENT              // ORDER into ROOT too
// ORDER ( -- ) the search order (searched first on the left, ROOT always last) and
// where definitions go
: ORDER ( -- )
    ." search: " GET-ORDER 0 ?DO .VOC LOOP  ." (ROOT)"
    CR ." definitions: " GET-CURRENT .VOC ;
FORTH-WORDLIST SET-CURRENT
