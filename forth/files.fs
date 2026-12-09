// files.fs: the directories, part of the kernel as editor.fs. The kernel holds this
// text right after editor.fs (.incbin in forth.s) and COLD compiles it with it.
//
//   DIR PWD CD CD.. MKDIR RMDIR   the directories
//   ADD-FILE OPEN DELETE SET-SIZE RUN   their entries
//   RECEIVE-FILE FREE-RANGE   a file from the PC onto the card, room for one
//   SHOW PLAY .FORMATS   a native picture, a native sound, the kinds and formats
//
// FORTH has no file system: blocks are found by their numbers. A directory is a
// catalogue of block ranges with names. Its entries point at blocks anywhere on the
// card, a program in SOURCE, a sound in DATA; the blocks themselves stay as they are,
// LOAD and BLOCK take them by number as before. A file is one range of blocks in a
// row: data files are the file's bytes and nothing else (no header in the blocks), so
// they stream straight into the sound's banks or the pixels.
//
// A directory block (the range DIRS) has the header of a source block with the magic
// $900DF11E: +4 the directory's name (32 characters), +36 the next block of the same
// directory, for more than 63 entries, +40 the directory above (0: this is the root),
// +44 .. +55 the version, the CRC and the time as a source block, +56 the kind 3. Then
// 63 entries of 64 bytes: +0 the name (32 characters, spaces after; first byte 0: a
// free entry), +32 the first block, +36 how many blocks, +40 the length in bytes, +44
// when it was added (the seconds since 1970-01-01), +48 the kind, +49 the format, +50
// the flags, +52 and +56 two cells for the kind (a picture: its width and height, a
// sound: its samples a second), +60 free. The volume block's +12 is the root
// directory's block (0: none yet; the first word that needs it makes it).
//
// Paths: names with / between them, from the current directory or, starting with /,
// from the root; .. is the directory above. Names are case-insensitive, up to 32
// characters. The words for the user are in FORTH, their helpers in FILES (ALSO FILES
// finds them).

DECIMAL

// -TRAILING ( a n -- a n' ) the string without the spaces (and control characters) at
// its end
: -TRAILING ( a n -- a n' )
    BEGIN DUP IF 2DUP + 1- C@ BL > 0= ELSE FALSE THEN WHILE 1- REPEAT ;

// FILES ( -- ) the vocabulary of the directories' helpers
VOCABULARY FILES
ALSO FILES DEFINITIONS

// ================================================================ the layout
// DIR-MAGIC ( -- x ) the first cell of a directory block
$900DF11E CONSTANT DIR-MAGIC
// DIR-ENTRIES ( -- n ) the entries of a directory block: 63 of 64 bytes, from byte 64
63 CONSTANT DIR-ENTRIES
// E-FIRST ( e -- a ) an entry's first block
: E-FIRST ( e -- a )  32 + ;
// E-COUNT ( e -- a ) an entry's number of blocks
: E-COUNT ( e -- a )  36 + ;
// E-LEN ( e -- a ) an entry's length in bytes
: E-LEN ( e -- a )  40 + ;
// E-TIME ( e -- a ) when an entry was added: the seconds since 1970-01-01
: E-TIME ( e -- a )  44 + ;
// E-KIND ( e -- a ) an entry's kind (a byte)
: E-KIND ( e -- a )  48 + ;
// E-FORMAT ( e -- a ) an entry's format (a byte)
: E-FORMAT ( e -- a )  49 + ;
// E-W ( e -- a ) an entry's first cell for its kind: a picture's width, a sound's
// samples a second
: E-W ( e -- a )  52 + ;
// E-H ( e -- a ) an entry's second cell for its kind: a picture's height
: E-H ( e -- a )  56 + ;

// UPC ( c -- c' ) a small letter a .. z as a capital
: UPC ( c -- c' )  DUP [CHAR] a [CHAR] z 1+ WITHIN IF 32 - THEN ;
// NAME= ( a1 n1 a2 n2 -- f ) the two names are the same (case-insensitive)
: NAME= ( a1 n1 a2 n2 -- f )
    ROT OVER <> IF DROP 2DROP FALSE EXIT THEN
    0 ?DO
        OVER I + C@ UPC  OVER I + C@ UPC  <> IF 2DROP FALSE UNLOOP EXIT THEN
    LOOP 2DROP TRUE ;
// .L ( a n w -- ) a string in a field of w characters: cut, or spaces after it
: .L ( a n w -- )  >R R@ MIN DUP R> SWAP - >R TYPE R> SPACES ;
// NOW ( -- secs ) the seconds since 1970-01-01 (read again when midnight came between)
: NOW ( -- secs )
    BEGIN DAYS @ CLOCK @ OVER DAYS @ <> WHILE 2DROP REPEAT  SWAP 86400 * + ;

// ================================================================ kinds and formats
// The kind says what a file is, the format how it is written. The kinds 0 .. 4 are
// those of a source block's header (+56): 0 an ordinary block, 1 a part of a larger
// program, 2 an application, 3 a directory, 4 documentation. The kinds from 16 are
// data. A format is a number within its kind: 0 not known (raw), 1 the flo32's own
// (the hardware shows or plays it as it is), the others the PC's formats, for
// storing them.

// KIND-NAME ( kind -- a n ) the name of a kind
: KIND-NAME ( kind -- a n )
    DUP 0 = IF DROP S" source" EXIT THEN
    DUP 1 = IF DROP S" part" EXIT THEN
    DUP 2 = IF DROP S" app" EXIT THEN
    DUP 3 = IF DROP S" dir" EXIT THEN
    DUP 4 = IF DROP S" doc" EXIT THEN
    DUP 16 = IF DROP S" text" EXIT THEN
    DUP 17 = IF DROP S" image" EXIT THEN
    DUP 18 = IF DROP S" sound" EXIT THEN
    DUP 19 = IF DROP S" video" EXIT THEN
    DUP 20 = IF DROP S" font" EXIT THEN
    21 = IF S" binary" ELSE S" ?" THEN ;

// FMT, ( kind format "name" -- ) a record of FORMATS: the kind, the format, the name
// (a file's extension, up to 5 characters)
: FMT, ( kind format "name" -- )
    SWAP C, C,  PARSE-NAME 5 MIN DUP C,  HERE 5 BL FILL  HERE SWAP MOVE  5 ALLOT ;
// FORMATS ( -- a ) the kinds and formats: 8 bytes each (FMT,), up to a kind of 255.
// The first name of a format is the one DIR shows; EXT>KIND takes them all.
CREATE FORMATS
     2  0 FMT, FB       2  0 FMT, BLK
    16  1 FMT, TXT     16  2 FMT, UTF8    16  3 FMT, MD      16  4 FMT, DOC
    16  5 FMT, DOCX    16  6 FMT, PDF     16  7 FMT, HTML    16  7 FMT, HTM
    16  8 FMT, CSV     16  9 FMT, RTF
    17  1 FMT, PIX     17  2 FMT, BMP     17  3 FMT, PNG     17  4 FMT, JPEG
    17  4 FMT, JPG     17  5 FMT, GIF
    18  1 FMT, PCM     18  2 FMT, WAV     18  3 FMT, MP3
    19  1 FMT, VID     19  2 FMT, AVI     19  3 FMT, MP4
    20  1 FMT, FNT
    21  1 FMT, IMG     21  2 FMT, BIN
    255 C,  ALIGN

// FORMAT-NAME ( kind format -- a n ) the name of a format: - for 0, ? for one that
// is not in FORMATS
: FORMAT-NAME ( kind format -- a n )
    FORMATS BEGIN DUP C@ 255 <> WHILE
        DUP C@ 3 PICK =  OVER 1+ C@ 3 PICK =  AND IF NIP NIP 2 + COUNT EXIT THEN
        8 +
    REPEAT DROP NIP IF S" ?" ELSE S" -" THEN ;
// EXT ( a n -- a' n' ) a name's extension: what is after its last . (n' 0: none)
: EXT ( a n -- a' n' )
    DUP 0 ?DO
        2DUP + I - 1- C@ [CHAR] . = IF  DUP I - /STRING  UNLOOP EXIT THEN
    LOOP + 0 ;
// EXT>KIND ( a n -- kind format ) the kind and the format of a file name, by its
// extension in FORMATS; one that is not there: binary, not known (21 0)
: EXT>KIND ( a n -- kind format )
    EXT FORMATS BEGIN DUP C@ 255 <> WHILE
        >R 2DUP R@ 2 + COUNT NAME= IF 2DROP R> DUP C@ SWAP 1+ C@ EXIT THEN
        R> 8 +
    REPEAT DROP 2DROP 21 0 ;

// ================================================================ directory blocks
// VOL ( -- a ) the volume block, block 0 (not a volume: -262)
: VOL ( -- a )  0 BLOCK DUP @ $900DCA4D <> IF -262 THROW THEN ;
// DIRS-RANGE ( -- u n ) the range DIRS: its first block and how many (-260 without)
: DIRS-RANGE ( -- u n )  S" RANGE DIRS" EVALUATE ;
// ENTRY ( u i -- e ) entry i of directory block u (its address in the block's buffer,
// until the next BLOCK); a block that does not match its CRC: -261
: ENTRY ( u i -- e )  SWAP BLOCK  DAMAGED? IF -261 THROW THEN  SWAP 64 * 64 + + ;
// DIR-NEXT ( u -- u' ) the next block of a directory (0: none)
: DIR-NEXT ( u -- u' )  BLOCK 36 + @ ;
// FREE-DIR ( -- u ) a block of the range DIRS that is not a directory block (all of
// them are: -267)
: FREE-DIR ( -- u )
    DIRS-RANGE OVER + SWAP ?DO
        I BLOCK @ DIR-MAGIC <> IF I UNLOOP EXIT THEN
    LOOP -267 THROW ;
// NEW-DIR ( parent a n -- u ) a new directory block, empty, named a n, below the
// directory parent (0: none, the root); changed, not written yet
: NEW-DIR ( parent a n -- u )
    FREE-DIR >R  R@ BUFFER  DUP 4096 0 FILL
    DIR-MAGIC OVER !  3 OVER 56 + C!  DUP 4 + 32 BL FILL
    >R 32 MIN R@ 4 + SWAP MOVE  R> 40 + !  UPDATE  R> ;
// ROOT-DIR ( -- u ) the root directory: the volume's (+12), made when there is none
: ROOT-DIR ( -- u )
    VOL 12 + @ ?DUP IF DUP BLOCK @ DIR-MAGIC = IF EXIT THEN DROP THEN
    0 S" /" NEW-DIR  DUP VOL 12 + ! UPDATE  SAVE-BUFFERS ;
// CWD ( -- a ) the current directory's block (0: the root)
VARIABLE CWD  0 CWD !
// HERE-DIR ( -- u ) the current directory (the root when CWD is not a directory)
: HERE-DIR ( -- u )
    CWD @ ?DUP IF DUP BLOCK @ DIR-MAGIC = IF EXIT THEN DROP THEN
    ROOT-DIR DUP CWD ! ;
// DIR-UP ( u -- u' ) the directory above directory u (the root: the root)
: DIR-UP ( u -- u' )  BLOCK 40 + @ ?DUP 0= IF ROOT-DIR THEN ;
// D-TITLE ( -- a ) EXTEND-DIR: a directory's name, 32 characters
CREATE D-TITLE  32 ALLOT
// EXTEND-DIR ( u -- u' ) a new block for the directory whose last block is u: the
// same name, the same directory above; u goes on with it
: EXTEND-DIR ( u -- u' )
    DUP BLOCK DUP 40 + @ SWAP 4 + D-TITLE 32 MOVE
    D-TITLE 32 NEW-DIR  TUCK SWAP BLOCK 36 + ! UPDATE ;

// ================================================================ entries
// F-A ( -- a ) FIND-ENTRY: the name looked for, its address
VARIABLE F-A
// F-N ( -- a ) FIND-ENTRY: the name looked for, its length
VARIABLE F-N
// NAME-IS ( e -- f ) entry e has the name F-A F-N
: NAME-IS ( e -- f )  F-A @ F-N @ ROT 32 -TRAILING NAME= ;
// FIND-ENTRY ( a n d -- u i -1 | 0 ) the entry named a n in directory d: entry i of
// its block u
: FIND-ENTRY ( a n d -- u i -1 | 0 )
    >R F-N ! F-A ! R>
    BEGIN ?DUP WHILE
        DIR-ENTRIES 0 DO
            DUP I ENTRY DUP C@ IF NAME-IS ELSE DROP FALSE THEN
            IF I TRUE UNLOOP EXIT THEN
        LOOP
        DIR-NEXT
    REPEAT FALSE ;
// FREE-ENTRY ( d -- u i ) a free entry of directory d: entry i of its block u (a new
// block for the directory when they are all taken)
: FREE-ENTRY ( d -- u i )
    BEGIN
        DIR-ENTRIES 0 DO DUP I ENTRY C@ 0= IF I UNLOOP EXIT THEN LOOP
        DUP DIR-NEXT ?DUP 0= IF DUP EXTEND-DIR THEN NIP
    AGAIN ;
// DIR-EMPTY? ( d -- f ) directory d has no entries
: DIR-EMPTY? ( d -- f )
    BEGIN ?DUP WHILE
        DIR-ENTRIES 0 DO DUP I ENTRY C@ IF DROP FALSE UNLOOP EXIT THEN LOOP
        DIR-NEXT
    REPEAT TRUE ;
// FREE-CHAIN ( d -- ) the blocks of directory d no longer directory blocks (free)
: FREE-CHAIN ( d -- )
    BEGIN ?DUP WHILE  DUP DIR-NEXT SWAP BLOCK 0 SWAP ! UPDATE  REPEAT ;
// (ADD) ( u n len kind format a n d -- ) a new entry named a n in directory d: blocks
// u .. u + n - 1, len bytes, of that kind and format, added now (the name there
// already: -268); changed, not written yet
: (ADD) ( u n len kind format a n d -- )
    >R 2DUP R@ FIND-ENTRY IF -268 THROW THEN
    R> FREE-ENTRY ENTRY >R
    R@ 64 0 FILL  R@ 32 BL FILL  32 MIN R@ SWAP MOVE
    R@ E-FORMAT C!  R@ E-KIND C!  R@ E-LEN !  R@ E-COUNT !  R@ E-FIRST !
    NOW R> E-TIME !  UPDATE ;

// ================================================================ paths
// P-DIR ( -- a ) PATH: the directory reached so far
VARIABLE P-DIR
// SLASH ( a n -- i ) where the first / is in a n (-1: none)
: SLASH ( a n -- i )
    0 ?DO DUP I + C@ [CHAR] / = IF DROP I UNLOOP EXIT THEN LOOP DROP -1 ;
// STEP ( a n d -- d' ) from directory d to the one named a n in it: .. the one above,
// . or nothing d itself (no such directory: -266)
: STEP ( a n d -- d' )
    >R
    2DUP S" .." NAME= IF 2DROP R> DIR-UP EXIT THEN
    DUP 0= IF 2DROP R> EXIT THEN
    2DUP S" ." NAME= IF 2DROP R> EXIT THEN
    R> FIND-ENTRY 0= IF -266 THROW THEN  ENTRY
    DUP E-KIND C@ 3 <> IF -266 THROW THEN  E-FIRST @ ;
// PATH ( a n -- d a' n' ) a path: the directory its last name is in, and that name
// (no path: -16)
: PATH ( a n -- d a' n' )
    DUP 0= IF -16 THROW THEN
    OVER C@ [CHAR] / = IF 1 /STRING ROOT-DIR ELSE HERE-DIR THEN P-DIR !
    BEGIN 2DUP SLASH DUP 0>= WHILE
        >R OVER R@ P-DIR @ STEP P-DIR !
        R> 1+ /STRING
    REPEAT DROP  P-DIR @ -ROT ;
// ?NAME ( a n -- a n ) a name for a new entry: not empty, not . or .. (-16), up to 32
// characters, else -19
: ?NAME ( a n -- a n )
    DUP 0= IF -16 THROW THEN  DUP 32 > IF -19 THROW THEN
    2DUP S" ." NAME= >R 2DUP S" .." NAME= R> OR IF -16 THROW THEN ;
// (OPEN) ( a n -- e ) the entry of a path (none: -266); its address until the next
// BLOCK
: (OPEN) ( a n -- e )  PATH ROT FIND-ENTRY 0= IF -266 THROW THEN ENTRY ;

// ================================================================ room for a file
// ALLOC-AT ( -- a ) FREE-RANGE, USED-END: the first block of the room found so far
VARIABLE ALLOC-AT
// ALLOC-N ( -- a ) FREE-RANGE: the blocks wanted
VARIABLE ALLOC-N
// ALLOC-LO ( -- a ) USED-END: the range's first block
VARIABLE ALLOC-LO
// ALLOC-HI ( -- a ) FREE-RANGE, USED-END: the block after the range
VARIABLE ALLOC-HI
// ALLOC-MOVED ( -- a ) FREE-RANGE: ALLOC-AT moved on in this round
VARIABLE ALLOC-MOVED
// EACH-ENTRY ( xt -- ) xt ( e -- ) for every entry of every directory (every directory
// block of the range DIRS)
: EACH-ENTRY ( xt -- )
    DIRS-RANGE OVER + SWAP ?DO
        I BLOCK @ DIR-MAGIC = IF
            DIR-ENTRIES 0 DO  J I ENTRY DUP C@ IF OVER EXECUTE ELSE DROP THEN  LOOP
        THEN
    LOOP DROP ;
// (USED) ( e -- ) USED-END: ALLOC-AT past the file of entry e, when it begins in
// ALLOC-LO .. ALLOC-HI - 1
: (USED) ( e -- )
    DUP E-KIND C@ 3 = IF DROP EXIT THEN
    DUP E-FIRST @ ALLOC-LO @ ALLOC-HI @ WITHIN 0= IF DROP EXIT THEN
    DUP E-FIRST @ SWAP E-COUNT @ +  ALLOC-AT @ MAX ALLOC-AT ! ;
// USED-END ( lo hi -- u ) the first block after every file that begins in lo .. hi - 1
// (lo: none)
: USED-END ( lo hi -- u )
    ALLOC-HI !  DUP ALLOC-LO ! ALLOC-AT !  ['] (USED) EACH-ENTRY  ALLOC-AT @ ;
// (CLASH) ( e -- ) FREE-RANGE: ALLOC-AT past the file of entry e when it overlaps
// ALLOC-AT .. ALLOC-AT + ALLOC-N - 1
: (CLASH) ( e -- )
    DUP E-KIND C@ 3 = IF DROP EXIT THEN
    DUP E-COUNT @ 0= IF DROP EXIT THEN
    DUP E-FIRST @ SWAP E-COUNT @ OVER + SWAP
    ALLOC-AT @ ALLOC-N @ + <  OVER ALLOC-AT @ > AND
    IF ALLOC-AT ! TRUE ALLOC-MOVED ! ELSE DROP THEN ;
// (FREE) ( n lo hi -- u ) the first n blocks in a row in lo .. hi - 1 that no file
// has; none: -271
: (FREE) ( n lo hi -- u )
    ALLOC-HI ! ALLOC-AT ! ALLOC-N !
    BEGIN FALSE ALLOC-MOVED !  ['] (CLASH) EACH-ENTRY  ALLOC-MOVED @ 0= UNTIL
    ALLOC-AT @ ALLOC-N @ + ALLOC-HI @ U> IF -271 THROW THEN  ALLOC-AT @ ;
// KIND-RANGE ( kind -- lo hi ) where files of a kind go: SOURCE for kinds below 16,
// DATA for the others
: KIND-RANGE ( kind -- lo hi )
    16 < IF S" RANGE SOURCE" ELSE S" RANGE DATA" THEN EVALUATE OVER + ;

// ================================================================ showing them
// .ENTRY ( e -- ) a line of DIR: name, kind, format, first block, blocks, bytes, added
: .ENTRY ( e -- )
    DUP 32 -TRAILING 25 .L
    DUP E-KIND C@ KIND-NAME 7 .L
    DUP E-KIND C@ OVER E-FORMAT C@ FORMAT-NAME 5 .L
    DUP E-FIRST @ 8 U.R
    DUP E-KIND C@ 3 = IF DROP EXIT THEN
    DUP E-COUNT @ 6 U.R  DUP E-LEN @ 10 U.R  SPACE E-TIME @ .STAMP ;
// (PWD) ( d -- ) the path of directory d below the root: /name/name ...
: (PWD) ( d -- )
    DUP BLOCK 40 + @ ?DUP IF
        RECURSE  [CHAR] / EMIT  BLOCK 4 + 32 -TRAILING TYPE
    ELSE DROP THEN ;
// F-KIND ( -- a ) RECEIVE-FILE: the file's kind
VARIABLE F-KIND
// F-FMT ( -- a ) RECEIVE-FILE: the file's format
VARIABLE F-FMT
// F-BLK ( -- a ) (READ): the file's first block
VARIABLE F-BLK
// F-CELL ( -- a ) SHOW: a colour of the palette, read from the file
VARIABLE F-CELL
// (READ) ( a off n -- ) n bytes of the file at F-BLK from its byte off on, to a
: (READ) ( a off n -- )
    BEGIN DUP 0> WHILE
        OVER 12 RSHIFT F-BLK @ + BLOCK  2 PICK 4095 AND +
        4096 3 PICK 4095 AND -  2 PICK MIN
        >R 3 PICK R@ MOVE
        R@ -  ROT R@ +  ROT R> +  ROT
    REPEAT DROP 2DROP ;
// S16 ( x -- n ) the low 16 bits of x, signed
: S16 ( x -- n )  $FFFF AND  DUP $8000 AND IF $FFFF0000 OR THEN ;
// ?FORMAT ( e kind format -- e ) entry e is of that kind and format (else -273)
: ?FORMAT ( e kind format -- e )
    2 PICK E-FORMAT C@ = >R  OVER E-KIND C@ = R> AND 0= IF -273 THROW THEN ;

FORTH-WORDLIST SET-CURRENT             // the words for the user into FORTH

// ================================================================ the words
// PWD ( -- ) the current directory's path
: PWD ( -- )  HERE-DIR DUP BLOCK 40 + @ IF (PWD) ELSE DROP [CHAR] / EMIT THEN ;
// DIR ( -- ) the current directory: its path, then a line for each entry: name, kind,
// format, first block, blocks, bytes, when it was added
: DIR ( -- )
    BASE @ >R DECIMAL
    CR PWD
    HERE-DIR BEGIN ?DUP WHILE
        DIR-ENTRIES 0 DO DUP I ENTRY DUP C@ IF CR .ENTRY ELSE DROP THEN LOOP
        DIR-NEXT
    REPEAT
    R> BASE ! ;
// CD ( "path" -- ) the current directory the one of the path (CD / the root, CD .. the
// one above)
: CD ( "path" -- )  PARSE-NAME PATH ROT STEP CWD ! ;
// CD.. ( -- ) the current directory the one above
: CD.. ( -- )  HERE-DIR DIR-UP CWD ! ;
// MKDIR ( "path" -- ) a new directory, empty (the name there already: -268)
: MKDIR ( "path" -- )
    PARSE-NAME PATH ?NAME
    ROT >R  2DUP R@ FIND-ENTRY IF -268 THROW THEN
    R@ -ROT 2DUP 2>R NEW-DIR
    0 0 3 0 2R> R> (ADD)  SAVE-BUFFERS ;
// RMDIR ( "path" -- ) a directory away: only an empty one (-270); not a directory:
// -266
: RMDIR ( "path" -- )
    PARSE-NAME PATH ROT FIND-ENTRY 0= IF -266 THROW THEN
    2DUP ENTRY DUP E-KIND C@ 3 <> IF -266 THROW THEN  E-FIRST @
    DUP DIR-EMPTY? 0= IF -270 THROW THEN
    DUP CWD @ = IF DUP BLOCK 40 + @ CWD ! THEN
    FREE-CHAIN  ENTRY 64 0 FILL UPDATE  SAVE-BUFFERS ;
// ADD-FILE ( u n len kind format "path" -- ) a new entry: blocks u .. u + n - 1 that are
// on the card already, len bytes; kind -1: the kind and the format by the name's
// extension, .MP3: sound, MP3. The blocks stay as they are.
: ADD-FILE ( u n len kind format "path" -- )
    PARSE-NAME PATH ?NAME  ROT >R
    3 PICK -1 = IF 2SWAP 2DROP 2DUP EXT>KIND 2SWAP THEN
    R> (ADD)  SAVE-BUFFERS ;
// OPEN ( "path" -- u n len kind format ) a file's entry: its first block, how many
// blocks, its length in bytes, its kind and format (none: -266)
: OPEN ( "path" -- u n len kind format )
    PARSE-NAME (OPEN) >R
    R@ E-FIRST @  R@ E-COUNT @  R@ E-LEN @  R@ E-KIND C@  R> E-FORMAT C@ ;
// SET-SIZE ( w h "path" -- ) a file's two cells for its kind: a picture's width and
// height for SHOW, a sound's samples a second and 0
: SET-SIZE ( w h "path" -- )
    PARSE-NAME (OPEN) TUCK E-H ! E-W ! UPDATE  SAVE-BUFFERS ;
// DELETE ( "path" -- ) a file's entry away (its blocks stay as they are, free for
// another file); a directory: -269 (RMDIR)
: DELETE ( "path" -- )
    PARSE-NAME (OPEN) DUP E-KIND C@ 3 = IF -269 THROW THEN
    64 0 FILL UPDATE  SAVE-BUFFERS ;
// RUN ( "path" -- ) LOAD a program's first block (kind 0 .. 2; else -272)
: RUN ( "path" -- )
    PARSE-NAME (OPEN) DUP E-KIND C@ 3 < 0= IF -272 THROW THEN  E-FIRST @ LOAD ;
// FREE-RANGE ( n kind -- u ) the first n blocks in a row that no file has, in the range
// for that kind: SOURCE (kinds below 16), DATA (none: -271)
: FREE-RANGE ( n kind -- u )  KIND-RANGE (FREE) ;
// RECEIVE-FILE ( u "path" -- ) a file from the PC (an image of it, as RECEIVE) into
// blocks u, u + 1, ... (u 0: in DATA, after the last file there) and a new entry for
// it; the kind and the format by the name's extension
: RECEIVE-FILE ( u "path" -- )
    PARSE-NAME PATH ?NAME
    2DUP 4 PICK FIND-ENTRY IF -268 THROW THEN
    2DUP EXT>KIND F-FMT ! F-KIND !
    ROT >R 2>R
    ?DUP 0= IF 21 KIND-RANGE USED-END THEN
    DUP RECEIVE
    RECEIVED @ DUP 4095 + 12 RSHIFT SWAP
    F-KIND @ F-FMT @ 2R> R> (ADD)  SAVE-BUFFERS ;
// SHOW ( "path" -- ) a picture of the flo32's own format (image, PIX: 1,024 bytes, the
// 256 colours of PALETTE, then width x height pixels, a byte each; SET-SIZE): the
// palette set, the pixels from the top left corner (cut at 640 x 480). They show where
// the screen shows graphics (GRAPHIC).
: SHOW ( "path" -- )
    PARSE-NAME (OPEN) 17 1 ?FORMAT
    DUP E-FIRST @ F-BLK !  DUP E-W @ SWAP E-H @   ( w h )
    256 0 DO  F-CELL I 4 * 4 (READ)  F-CELL @ PALETTE I CELLS + !  LOOP
    480 MIN 0 ?DO
        PIXEL-RAM I 640 * +  OVER I * 1024 +  2 PICK 640 MIN (READ)
    LOOP DROP ;
// PLAY ( "path" -- ) a sound of the flo32's own format (sound, PCM: 16-bit samples,
// signed, the low byte first, at SAMPLE-RATE) from the start to its end; a key stops it
// (it stays for the input). Between two blocks it is silent for a moment (the card).
: PLAY ( "path" -- )
    PARSE-NAME (OPEN) 18 1 ?FORMAT
    DUP E-FIRST @ SWAP E-LEN @                     ( u len )
    SOUND-ON
    BEGIN DUP 0> KEY? 0= AND WHILE
        OVER BLOCK OVER 4096 MIN
        0 ?DO  DUP I + DUP C@ SWAP 1+ C@ 8 LSHIFT OR S16 SAMPLE  2 +LOOP DROP
        4096 - SWAP 1+ SWAP
    REPEAT 2DROP ;
// .FORMATS ( -- ) the kinds and the formats: the kind, its name, the format, its name
// (the extension EXT>KIND takes)
: .FORMATS ( -- )
    BASE @ >R DECIMAL
    FORMATS BEGIN DUP C@ 255 <> WHILE
        CR DUP C@ DUP 4 .R SPACE KIND-NAME 7 .L
        DUP 1+ C@ 3 .R SPACE  DUP 2 + COUNT TYPE
        8 +
    REPEAT DROP
    R> BASE ! ;

ONLY FORTH DEFINITIONS
