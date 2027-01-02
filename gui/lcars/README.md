# LCARS: a GUI for the flo32 FORTH

Frames of bars and elbows around one to four panes of text or graphics, in 20
layouts; menus in the vertical bars; three pop-ups; a FORTH console in a pane. The
keyboard and the mouse alike. All of it is FORTH: `lcars.fb`, source blocks from
10000, its words in the vocabulary `GUI`. It needs the vocabulary FILE (the
directories, `../../forth/source/file.fb`), which COLD loads from the card.

```
(make card in ../../forth puts LCARS, LEDIT, TEDIT, the MP3 and WAV player and the astronomy viewer onto the card with everything else)

make update PORT=COM4      LCARS, LEDIT, TEDIT, the player and the astronomy viewer: the blocks that changed, nothing to type
                           (../../forth/README.md); then COLD and 10000 LOAD on the board
or one file at a time, by hand:
make send PORT=COM4        build/lcars.blk then the terminal
> 10000 RECEIVE            on the board: the blocks 10000 .. 10099
> 10000 LOAD               loads it and starts it (once loaded: only starts it);
                           LEDIT and TEDIT are loaded with it
> LCARS                    starts it again
```

The blocks 10000 .. 19999 are reserved for LCARS and the programs that belong to it:
LCARS itself 10000 .. 10099, LEDIT (source blocks) 11000 .. 11037, TEDIT (text files)
12000 .. 12029, the MP3 and WAV player 13000 .. 13023, the astronomy viewer 19000 .. 19105 (both loaded when they are first used). **`10000 LOAD` loads the first three** (about a second, 136 KB of the dictionary),
then starts LCARS; `11000 LOAD` and `12000 LOAD` without LCARS load all three too. So
after `make send` the card needs the blocks of LEDIT and TEDIT of the same version
(`make send-ledit`, `make send-tedit`); when one of them has no source blocks there,
LCARS loads without it.

It uses the kernel's two GUI globals (`../../forth/memory.md`, the globals):
`GUI-CODE` is 1 (`LCARS-CODE`) while LCARS runs and 0 again when it ends, and LCARS
does not start while it is not 0 (no GUI starts twice); the LOAD puts `LCARS`'s xt
into `GUI-XT`, so `GUI-XT @ EXECUTE` starts it again (the GUI loaded last). A
program that takes the whole screen asks `GUI-CODE @` first (Chess refuses to start
inside LCARS's console).

![the 20 layouts](preview-layouts.png)

![the pop-ups and the console](preview-popups.png)

(The layouts are the board's own screens: the pixels and the text cells read back over
the serial line. The pop-ups are drawn on the PC, by the same code.)

## Using it

| | keyboard | mouse |
|---|---|---|
| a menu item | F1 .. F12 (the items in order), Up / Down and Enter, or its first letter (two items with it: the letter selects the next of them, Enter runs it) | a click on it; the wheel selects (not in BROWSE) |
| back, and out at the top | ESC | a click on an elbow |
| a confirmation | Left, Right, Tab and Enter; Y, N; ESC cancels | a click on a button |
| a pop-up menu | Up, Down, Enter, a letter; ESC: none | a click on a label; elsewhere: none; the wheel selects |

**A program chooses its layout**: the layout is a part of the program, there is no layout
set for all of LCARS. **A helper** changes no layout: it takes one area of the program
shown, one only. The main screen has the layout BRIDGE, with the helpers CLOCK, TASKS and
MEMORY beside its text.

![programs, and helpers in their areas](preview-programs.png)

(The main screen, SYSTEM, SCAN, BROWSE; the helper SCAN in area 2; the choice of a helper.)

The main menu starts the programs:

| program | layout | what |
|---|---|---|
| **SYSTEM** | delta | the processor, the memory, the date and time, how long it runs, the temperature of the RTC board's DS3231 in degrees Celsius, the card (time, seconds up and temperature new each second); the helpers TASKS and MEMORY |
| **BROWSE** | stacked | the files and directories, the entry selected below; edit a text, new text, new directory, rename, copy, delete, undelete |
| **FILES** | single | the current directory, all of a file in one line; a click selects, a double-click opens |
| **MUSIC** | stacked | the MP3 and WAV player (below) |
| **FORTH** | open | the console |
| **ASTRO** | its own | the astronomy viewer SKYVIEW: the sky now, or at another time (below) |
| **LAYOUTS** | each | shows the 20 layouts with their panes' sizes, for who writes a program: NEXT, PREV, LIST (a pop-up menu), MENUS (a menu at the other elbows too, or none). It changes no other program |
| **SCAN** | closed | graphics |
| **EXIT** | | a confirmation, then out |

SYSTEM and SCAN have the menu RENEW (all anew), BACK. Beside each of the
three areas on the right the main screen has the button **HELPER**: it lists CLOCK, TASKS,
MEMORY, SCAN and NONE (the area is free), starting at what is there, and the one chosen goes
into that area. A helper that is in another area already moves. The choice stays until LCARS
is loaded again.

**FILES** shows the current directory in one wide pane: its path, then a line for each entry
with name, kind, type (the format), bytes, and when it was written (`FILE-INFO` ( e w -- )
makes the line, never longer than w columns; a name that is too long is cut). `..` comes
first, then the directories, then the files, both sorted by name as in BROWSE and `DIR`, in BROWSE's colours.

- **A click selects** a file or a directory; the keys select as in BROWSE.
- **A double-click opens** it (the same line again within half a second; also Enter, or OPEN):
  a directory goes in, `..` goes up, an **app** is run after the GUI (FILE's `RUN`), and
  another file goes to the program for its kind:

| kind | opened with |
|---|---|
| app (FB, SCM) | `RUN`: source blocks or a text file, FORTH or Scheme (which is loaded when needed) |
| text (all but DOCX, PDF) | TEDIT |
| source, part, doc (blocks) | LEDIT, at the first block |
| image PIX, BMP, PNG, JPEG | shown on the whole screen (`SHOW`), in the middle; the keys go on to the next picture, see below |
| sound PCM | played (`PLAY`); a key or a click stops it |
| sound MP3, WAV | the player MUSIC, which starts with this file; BACK leads to the list again |
| ZIP | asks, then unpacks it into a directory with its name beside it (FILE's `UNZIP`; Ctrl-C ends it), which is then selected. Files that are there already stay |
| others | the message NO PROGRAM FOR THIS KIND |

**From picture to picture.** While a picture is shown, Right, Down, Page Down, the space bar or
the wheel down shows the next picture of the list, and Left, Up, Page Up or the wheel up the one
before; other files are passed over, and at the ends the picture stays. The one shown stays until
the next has been read, with READING and its name in the bottom line; a picture that cannot be
read says why there, and the keys go on from it. Keys pressed meanwhile are taken together, so
several pictures can be passed without reading them. Any other key (Esc) or a click leads back to
the list, with the last picture selected; Ctrl-C ends the reading, too.

**The scroll bar** at the right side of the list (FILES and BROWSE) shows when there are
more entries than rows: drag its slider, or click beside it to bring it there. The
selected entry stays selected, though it may be out of sight; the next key that selects
brings the list back to it.

After a program that runs inside the GUI the list is there again with the same entry
selected. A program of your own takes a kind with `OPENS` ( xt kind format -- ), xt ( e -- )
with the entry's record: `ALSO GUI  ' MY-VIEWER 17 5 OPENS  PREVIOUS` for GIF; format -1 is
any, and the last one counts. The menu: OPEN, UP, ROOT, FIND, RENEW, BACK.

BROWSE shows the current directory: its path, then `..` (the directory above; not in
the root), the directories, then the files, each with its kind and length.
Directories are PEACH, apps MINT, the other files LAVENDER. Up, Down, Page Up, Page
Down, Home, End and a letter select, and so does a click; Enter or a double-click (the
same line again within half a second, as in FILES) opens: `..` goes up (Backspace
too), a directory goes in, an **app** (kind 2) is run: the GUI ends, then
FILE's `RUN` starts it. An app that says `GUI-AGAIN` while it is loaded gets LCARS
back when it ends, on the page it was started from (BROWSE or FILES, the same directory,
the app selected). All the games do, the demo, the slideshows and the Scheme too: `[DEFINED] GUI-AGAIN [IF]
GUI-AGAIN [THEN]` is their first line; Chess, with a GUI screen of its own, says it after
its `GUI-RUN`, which clears it. After the others FORTH's prompt comes. A **text** (TXT, UTF8, MD, DOC) shows its first lines in
pane 1, and the wheel scrolls it there, 3 lines a click; over the list the wheel selects
the next entry. **Another file** goes to the program for its kind, as in FILES (the table
above): a picture is shown, a sound played, an MP3 or WAV starts the player, blocks go into LEDIT.
**Opened again (one more double-click), or with EDIT, a text goes into the editor TEDIT** (below; loaded with
LCARS), and after it BROWSE comes back with the file
selected. Its menu: OPEN, EDIT, UP, ROOT, FIND, BACK. **FIND** (Ctrl-F too, and in FILES) asks
for a part of a name and lists all files and directories of the card that have it, on a screen of its own: the
name, then its directory; the details below. Enter, a double-click or GO TO goes to that directory in BROWSE
(or FILES) with the file selected; EDIT opens a text; FIND or Ctrl-F asks again, ESC or BACK goes back to where it was.
**IN TEXTS** (Ctrl-T, in BROWSE and FILES too) looks for a text in all text files of the card (FILE's `FIND-TEXT`):
below the list are the lines that have it, with their numbers. Enter, a double-click or EDIT opens TEDIT
at the first one, F5 goes to the next; after it the search is made again. When no name has the text, FIND offers
to look in the texts. The second
menu, F7 .. F12, changes things: NEW TEXT (a name, then the editor), NEW DIR (the key Insert too), RENAME, COPY (a directory with all that is in it; it says which file it is at), DELETE (the key
Delete too; it asks first; a directory goes with all that is in it, and the question says how many files that are: UNDELETE does not bring those back) and UNDELETE, which offers the name deleted last. A name is
typed into a pop-up (`ASK$`): Enter takes it, ESC does not. The current directory changes with it (`DIR`, `CD` see it). Pane
1 shows the details of the selected entry (`FILE-DETAILS` ( row -- )): name, path, kind,
format, when it was written, bytes, the blocks (how many, the first and the last, or the
number of pieces) and their area (SOURCE or DATA); for a program whether it holds source
blocks or a text, for an image its size in pixels, for a ZIP archive how many files and bytes it holds, for a PCM sound its length and mono or
stereo; for a directory (`..`: the one above) the number of entries and the bytes of its
files. The status shows the number of entries. In a pane of 32 columns or
less a row is only the name.

The console: type a line, Enter runs it (`EVALUATE`); what FORTH prints goes into the
pane, then `ok` or the error, and the stack's depth in the status. Up gives the last
line again. Its menu: CLEAR, WORDS, ORDER, STACK (`.S`), BACK. The stack is FORTH's
own: what a line leaves on it is there after the GUI too.

When it ends, the screen is all text and blank, the text window all 60 rows, the
cursor at the top; the palette and the mouse are as they were. What was on the screen
before is not kept.

## How it is drawn

- **The bars and the elbows are graphics blocks**, their text drawn into the pixels
  from font 4, the LCARS font (copied once into memory, with font 0: the font RAM is slow to
  read). A horizontal
  bar is 12 high, its free end round. Each frame (everything that hangs together)
  is one colour.
- **The title and the status are inside the bars**: black text, 2 pixels above and
  below, with a black line 4 pixels before and after it. The lines are set by
  `T-LINES` (the title) and `S-LINES` (the status): 0 none, 1 before, 2 after, 3 both
  (the default). For a title without lines:
  `ALSO GUI 0 T-LINES ! PREVIOUS LCARS` A vertical
  bar is 8 x + 4 wide for labels of x characters, 2 pixels on each side, 20 at least.
  Black lines (2 pixels) cut the bars into pieces.
- **Smooth corners**: each pixel of a round edge counts which of 16 points (4 x 4)
  lie inside, and is drawn in that share of its colour. The GUI's 8 colours are in
  the start palette in 8 shades each, 192 + 8 c + s (`$C0` .. `$FF`), the shades towards
  black; the other 192 colours (`../../computer/README.md`) are free for the screens. After
  a program or a picture that changed the palette the GUI puts the start's back.
- An **elbow** is a box of (bar width + 12) x 24: the outer corner round with the bar's
  width (24 at most), the inner one with 12, turned any of four ways.
- **The panes** are whole 8 x 8 blocks, text or graphics. A text pane has its own cursor
  and scrolls by itself (the screen's text window is all 60 rows; the rows of text
  under the bars are hidden by their graphics blocks). The blitter scrolls it (`BLIT`
  on the text cells) and blanks it (`BFILL`).
- **The LCARS font** is font 4 of the font RAM (`L-FONT`), which the computer starts
  with (`../../display/tools/lcars_font.py`, `../../display/preview-lcarsfont.png`):
  capitals 5 x 7 with upright strokes 2 pixels wide, like the screens' tall, narrow,
  heavy type; the small letters are small capitals (5 high), as LCARS sets them. The
  bars' text (`GLYPH`) and the panes' text (`P-PEN`: font 4 in byte 1) use it; LEDIT's
  block text stays in font 0 (source wants its small letters). Its `$80 - $8F` are
  frame pieces for text cells (round bar ends, an elbow's corners), `$A0 - $FF` the
  characters inverted (a label in the ink's colour, black letters). Programs use fonts
  5 .. 7 (the games: 5), so nothing overwrites it; a bitstream from before 2026-12-15
  has font 4 blank (the bars' text is then missing): `make burn`.
- **The names of files are in font 0** (`N-FONT`, Latin-1), which has proper small letters: in
  the lists, the paths, the details, the player, the pop-ups' fields and TEDIT's bar. A
  program writes one into a pane with `P-NAME` ( a n -- ) or `NAME-FIELD` ( a n w -- ), and
  into the pixels between `F-NAMES` and `F-LCARS`.
- **The bars and boxes** are `G-RECT`s, which the blitter fills.
- **A pop-up** is drawn into the pixels; the blocks under it become graphics, and what
  was there (the pixels, the blocks' LAYERs) goes back when it closes. The text under it
  stays in the text RAM all the while, and what is written there meanwhile (SYSTEM's
  clock) keeps the cell's LAYER (`P-PUT`), so it shows only afterwards. The pixels are kept in `UNDER`, the last 76,800
  bytes of the screen's spare memory (`SPARE-RAM`, `../../forth/memory.md`), so the
  blitter copies them both ways (until 2026-12-15 a buffer in the dictionary, copied
  a line at a time with `MOVE`).
- **FORTH's output into a pane**: the task's `'EMIT` (UP + 16, `../../forth/memory.md`)
  points at the pane's `P-EMIT` while a word runs (`CAPTURE`).

## The layouts

The screen is divided into tiles that never overlap. **Every elbow has room for a menu**
in its vertical bar, and a menu is optional everywhere: a screen has up to four, 0 .. 3.
A bar is as wide as its menus' labels need (8 x + 4), or narrow (20) without a menu, and
the panes get the rest. The sizes below, columns x rows, are those in
LAYOUTS: only menu 0, with labels of 5 letters.

| | layout: `L-` and its name | panes, from pane 0 | menus, from menu 0 | title | status |
|---|---|---|---|---|---|
| 0 | single | 1: 71x55 | left | top bar, right | - |
| 1 | stacked | 2: above 71x27, below 71x25 | left of each | upper bar, right | lower bar, right |
| 2 | open | 1: 71x52 | left: upper, lower half | top bar, right | bottom bar, right |
| 3 | mirrored | 1: 70x55 | right | top bar, left | - |
| 4 | paired | 1: 66x52 | upper left, upper right, lower left, lower right | top bar, middle | bottom bar, middle |
| 5 | side | 2: left 30x55, right 33x55 | beside each | right top bar, right | - |
| 6 | closed | 1: 66x52 | as paired | top bar, left | bottom bar, left half |
| 7 | triple | 3: above 71x27; below 33x25 twice | beside each pane | upper bar | lower right bar |
| 8 | delta | 3: above 33x27 twice; below 71x25 | beside each pane | upper right bar | lower bar |
| 9 | column | 3: left 33x55; right 33x26 over 33x25 | beside each pane | left bar | lower right bar |
| 10 | column-r | the same mirrored: pane 0 on the right | beside each pane | right bar | lower left bar |
| 11 | rows | 3: 71x16, 71x15, 71x15 | left: upper, lower half | top bar | bottom bar |
| 12 | pillars | 3: 21x55, 20x55, 20x55 | beside each pane | left bar | right bar |
| 13 | quad | 4: above 33x27 twice; below 33x25 twice | beside each pane | upper right bar | lower right bar |
| 14 | bridge | 4: left 41x55; right 25x16, 25x15, 25x16 | beside each pane | left bar | lowest right bar |
| 15 | deck | 4: above 71x27; below 21x25, 20x25, 20x25 | beside each pane | upper bar | lower right bar |
| 16 | keel | 4: below 71x25; above 21x27, 20x27, 20x27 | beside each pane | upper right bar | lower bar |
| 17 | bands | 4: 71x10; 33x26, 34x26; 71x10 | left: upper, lower half | top bar | bottom bar |
| 18 | wings | 4: left 21x55; middle 20x26 over 20x25; right 20x55 | beside each pane | left bar | right bar |
| 19 | cross | 4: above 33x27 twice; below 33x25 twice; the four elbows in the middle | beside each pane | upper right bar | lower right bar |

Pane 0 is the program's own, the large one where there is one; helpers go into the others. In the narrow bars of 12, 16 and 18 a long title is cut.

![up to four menus, one at each elbow](preview-menus.png)

(PAIRED, COLUMN, QUAD, DECK, WINGS, CROSS with a menu at every elbow.)

- A layout shows the menus it has elbows for (menu 0 .. elbows - 1); the others are left
  out, their keys too. So the menu that is always needed is menu 0.
- F1 .. F12, Up, Down and the letters go through all the menus shown, menu 0 first.
- A tile of half the screen holds 7 or 8 buttons, the small ones of BRIDGE 4. Items
  that do not fit are not drawn (no click), but the keys still run them.
- Labels of 15 letters at every elbow leave the narrow panes of 12, 15, 16 and 18 only 8
  columns: short labels there.

**A layout of your own** is made of tiles (`LCARS: tiles`): `TILE` ( x xe y ye dir c n -- )
draws an elbow in the corner dir (0 top left, 1 top right, 2 bottom left, 3 bottom
right), its two bars in colour c, makes pane n of what is left, and puts menu n into the
vertical bar when the screen has one. `2-COLS` and `3-COLS` place the columns; they take a
mask of the menus in each (1, 2, 4, 8 for menu 0 .. 3), for the bars' widths. `COL1 COL2
COL3 WIDE` give x and xe, `ABOVE UPPER LOWER TALL` the y, ye and dir:

```
: L-QUAD ( -- )   // two above, two below
    5 10 2-COLS  COL1 ABOVE LAVENDER 0 TILE
    COL2+ ABOVE PINK 1 TILE  X2 632 228 PINK TITLE-IN
    COL1 LOWER ORANGE 2 TILE
    COL2+ LOWER PEACH 3 TILE  PEACH S-LOWER  4 #PANES ! ;
```

A program uses it as any other: `' L-MINE` in its `SCREEN`. For LAYOUTS it gets a line in
`M-LAYOUTS`.

## A program of its own

A screen is a record: menu 0, menu 1 (0: none), the handler of the other keys, the
init that fills the panes, the layout, the title, the status. `GUI-RUN` shows it at the top;
inside the GUI a menu item can show another with `SCREEN-RUN` (ESC comes back).

```
ALSO GUI
: HELLO  0 PANE  S" HELLO" HEAD  S" A PROGRAM OF ITS OWN" P-TYPE ;
: SAY  S" HI THERE" MESSAGE ;
: SURE  S" REALLY?" CONFIRM? IF BACK THEN ;
MENU M-MINE  ' SAY ITEM" SAY"  ' SURE ITEM" QUIT"  END-MENU
M-MINE 0 ' MENU-KEYS ' HELLO ' L-STACKED SCREEN S-MINE  TEXT" MINE"  TEXT" READY"
H-CLOCK 1 S-MINE HELPER-AT          // a helper in pane 1
PREVIOUS
ALSO GUI S-MINE GUI-RUN PREVIOUS
```

**A helper** is a word that writes the pane chosen, from its top left corner, in the size it
finds (`P-COLS P-ROWS`). It has no menu and gets no keys. With TRUE it runs again each
second, writing over the old text (`H-HEAD H-CR H-END` do not blank the pane first); with
FALSE once. An error in it shows its code, and the pane is free. A line in `M-HELPERS` puts
it into the list of the HELPER buttons.

```
: W-DEPTH ( -- )  S" STACK" H-HEAD  S" DEPTH " P-TYPE DEPTH P-.  H-END ;
' W-DEPTH TRUE HELPER H-DEPTH
H-DEPTH 1 S-MINE HELPER-AT
```

| word | stack | what |
|---|---|---|
| `MENU` `ITEM"` `END-MENU` | | a menu: `MENU name  xt ITEM" LABEL" ...  END-MENU` (15 characters a label) |
| `SCREEN` `TEXT"` | ( ma mb handler init layout "name" -- ) | a program's screen with its layout (an xt: `' L-QUAD`), then its title and its status |
| `MENU-AT` | ( m n scr -- ) | menu n (0 .. 3) of the screen is m, 0 none; for menus 2 and 3, or to change one (then `REDRAW`) |
| `LAYOUT!` | ( layout scr -- ) | another layout for the screen (then `REDRAW`) |
| `HELPER` | ( xt live "name" -- ) | a helper; `name` ( -- h ) |
| `HELPER-AT` | ( h n scr -- ) | helper h in pane n of the screen, 0 none |
| `PLACE` | ( h n -- ) | the same while the screen is shown: at once; a helper moves |
| `M-HELPER` | ( -- m ) | the menu with the button HELPER; as menu n (1 .. 3) of a screen it is for pane n: `M-HELPER 2 S-MINE MENU-AT` (`DO-HELPER` is its item's xt, for a menu of your own) |
| `H-HEAD` `H-CR` `H-END` | ( a n -- ), ( -- ), ( -- ) | in a helper: a heading; the rest of the row blank and the next; the rest of the pane blank |
| `DRAG` | ( code -- ) | said by the handler of a click (`CLICK` + code): while the button stays down it gets `DRAGGED` + code when the pointer moves, and every 60 ms |
| `SCROLLBAR` | ( col row rows code -- ) | in a screen's init: a scroll bar in that column of the screen |
| `SB-SHOW` | ( top rows n -- ) | its slider: of n rows, rows are shown from top on (all of them: no bar) |
| `SB-EVENT` | ( x -- x 0 \| top -1 ) | in the handler, first: an event of the bar gives the first row wanted |
| `G-BACK` | ( -- a ) | what ESC and a click on an elbow do: `BACK`; a screen's init can put its own xt there |
| `ON-DEMAND` | ( a n u -- ) | run FORTH's word a n, a program from block u on: LOADed the first time (`S" MUSIC" 13000 ON-DEMAND`) |
| `GUI-RUN` | ( scr -- ) | the GUI with scr at the top (`LCARS` is `S-MAIN GUI-RUN`) |
| `SCREEN-RUN` | ( scr -- ) | another screen, from inside the GUI; the one before it again after |
| `BACK` | ( -- ) | leave the screen |
| `G-TICK` | ( -- a ) | an xt `EVENT` runs while it waits (SYSTEM's clock); 0 none; a new page of pane 0 ends it |
| `G-QUIT` `G-RUN` | ( -- a ) | TRUE: leave all screens at once; a block to `LOAD` after the GUI (0: none) |
| `G-CMD` | ( -- a ) | a line of FORTH (counted) run after the GUI: `RUN` and an app's name |
| `MENU-KEYS` | ( x -- ) | the handler of a menu (Up, Down, Enter, letters) |
| `REDRAW` | ( -- ) | the screen anew: layout, init, helpers |
| `PANE` `#PANES` | ( n -- ), ( -- a ) | the pane to write in, how many the layout has |
| `P-EMIT` `P-TYPE` `P-CR` `P-.` `P-PAGE` | | as `EMIT TYPE CR . PAGE`, into the pane |
| `P-WORDS` | ( a n -- ) | text whose words stay whole: one that does not fit goes to the next row |
| `P-INK!` | ( c -- ) | the colour of the text from now on (0 .. 7) |
| `HEAD` | ( a n -- ) | the pane blank, a heading |
| `P-TEXT` `P-GRAPHIC` | ( -- ) | the pane's blocks text or graphics, blank |
| `P-PX0` `P-PW` `P-PH` | ( -- x y ), ( -- w ), ( -- h ) | the pane in pixels, for `P! P-LINE G-RECT ...` |
| `CAPTURE` | ( xt -- code ) | runs xt, what it prints into the pane; the error's code (0: none) |
| `MESSAGE` | ( a n -- ) | the status message: 3 seconds, or to the next key or click |
| `CONFIRM?` | ( a n -- f ) | CANCEL or CONFIRM |
| `POPUP` `POPUP-AT` | ( m x y -- i ), ( m x y i -- i ) | a pop-up menu of m's labels: the one chosen, -1 none; `POPUP-AT` starts at item i |
| `STATUS!` | ( a n -- ) | a new status |
| `T-LINES` `S-LINES` | ( -- a ) | the black lines beside the title, the status: 0 none, 1 before, 2 after, 3 both |
| `SHADE` `FULL` | ( c level -- n ), ( c -- n ) | a colour's palette number: level 0 .. 8, full |
| `ORANGE LAVENDER PINK MINT PEACH BLUE RED YELLOW` | ( -- c ) | the colours, 0 .. 7 |

The shadow blocks (10001, 10003, ...) say what each word does: `10000 DOC`, or F10 in
the editor.

## LEDIT: the block editor

`ledit.fb`, blocks 11000 .. 11037: EDIT in an LCARS frame. The same block on the whole
screen (the 72 x 56 characters all shown), the same keys and the same words underneath
(the vocabulary EDITOR: `ED-BUF ED-LOAD ED-SAVE ED-TEXT-KEY ...`); only the screen and
the questions for a number are its own.

```
make send-ledit PORT=COM4       build/ledit.blk, then the terminal
> 11000 RECEIVE                 on the board: the blocks 11000 .. 11037
> 11000 LOAD                    loads it (LCARS and TEDIT too, not started, when
                                not loaded) and edits block SCR (1024 below 1024);
                                once loaded it only edits
> 1030 LEDIT                    edits block 1030
```

The text is as far right as it goes (x 64 .. 639). The top bar: the block and its
title; it turns red while there are changes not written. The bottom bar: INSERT /
OVER (overwrite), the line and the column, NEXT and the block `LOAD` goes on with, the type
(BLOCK, PART, APP, DOC), the language (FORTH or SCHEME: the block's format), CHANGED. The menu in the left bar
(lavender, the frame orange): a button for each key, the key on the first line, what
it does on the second (cut to 5 characters: RESTO, SHADO); a click on one is that key.
A click on the text or the title puts the cursor there.

| key | |
|---|---|
| F1 | title / text (Up from the first line goes to the title too) |
| F2 F3 | write the block, restore it from the card |
| F4 | the next block (LOAD goes on with it): a pop-up asks for the number |
| F5 F6 | insert, delete a line |
| F7 | the block's type: block, part, app, doc |
| F8 | the details: version, shadow block, type, language, when it was written (new) |
| F9 | the block's language: FORTH or Scheme (its format; `../../forth/lisp.md`) |
| F10 | go to the shadow block and back |
| F11 | the shadow block (asked in a pop-up) |
| F12, ESC, an elbow | exit; with changes not written a confirmation first |
| Page Up / Page Down | the block 2 before / after (not with changes) |
| Ctrl-B | the mark, on and off: what is between it and the cursor is marked (new, as the next three) |
| Ctrl-C Ctrl-X Ctrl-V | copy, cut, paste: the marked text, or the whole line when nothing is marked |
| Ctrl-Z | undo: the last change back, then the one before (new; `^Z UN` in the menu) |
| Ctrl-Y | redo: what Ctrl-Z took back, step by step (new; `^Y RE` beside it) |
| Ctrl-F | find: a pop-up asks what (new, as the next two; the three are buttons in the top bar) |
| Ctrl-G | find the next one, in this block and in those that follow |
| Ctrl-R | replace, in this block |
| Ctrl-D | go to where the word under the cursor is defined (new; a button in the bottom bar) |
| Ctrl-O | back to where Ctrl-D was used, up to 16 times |
| Ctrl-L | write the block and load its program, FORTH or Scheme; an error: the cursor there (new; `^LOAD` in the top bar) |
| Ctrl-W | what the word under the cursor does, in a box (new; `^WORD` in the bottom bar) |
| Delete, Backspace | a character, or the marked text |
| Insert | insert / overwrite |
| dragging the mouse | marks |
| the wheel | the cursor 3 lines up or down (a block is always shown whole) |

**Copy and paste.** The copy stays when another block comes on the screen (Page Up, Page Down,
F4, F10) and when LEDIT is left, until LCARS is loaded again. TEDIT has the same copy, so text
goes from a block into a file and back; there Ctrl-B, Ctrl-C, Ctrl-X and Ctrl-V do the same as
F6 .. F9, and Ctrl-Z as F1. A whole line (copied without a mark) is pasted above the cursor's line, other text
at the cursor, and in the place of marked text. To move whole lines, put the cursor in column
0, Ctrl-B, go down so many lines, Ctrl-X.

A block has 56 lines of 72 characters. When a paste, or a cut that joins two lines, does not
fit, nothing is changed and LEDIT says NO ROOM FOR THE LINES or A LINE GETS TOO LONG; no text
is pushed out of the block. A tab goes to the next multiple of 8. EDIT, the editor of the kernel,
has no copy and paste and no undo.

**Undo.** Ctrl-Z takes back the last 63 steps: the text, the title, the type, the language, the
next and the shadow block. Characters typed one after the other are one step, and so are
Backspaces and Deletes. F3 (the block from the card) can be undone too, and undo goes back past
F2: the block is then CHANGED again. Back at what the card has, CHANGED goes out. The steps are
those of the block on the screen: with another block, or out of LEDIT, they are forgotten.

**Redo.** Ctrl-Y brings back what Ctrl-Z took away, as many steps as were undone, with the cursor where it was
after each change. Moving the cursor, marking, copying and F2 keep the steps; the next change to the block
drops them. TEDIT has the same key.

**Find.** Ctrl-F and Ctrl-G go to the next place after the cursor. After the last one in the block
the search goes on in the block 2 further, as Page Down does (source blocks from a source
block, shadow blocks from a shadow block), up to the last source block without a gap, and from
there on in the first one of this row. So a whole program is searched, wherever one is in it.
Small and capital letters are the same. A place is whole in one line. With changes not
written LEDIT stays and says in which block the next place is: F2, then Ctrl-G goes there. A key
stops a long search.

**To the definition.** Ctrl-D takes the word under the cursor (or left of it). It looks in the
text of the program on the screen first, loaded or not: in this block and those before it, then
in those after it, for the word behind `:` `CODE` `CREATE` `VARIABLE` `CONSTANT` `VALUE` `MENU`
... (in a Scheme block `define`, `define-macro`, `define-syntax`). If it is not there, the word is
looked up in the dictionary, and the kernel's `SOURCE-OF` tells the block it was LOADed from: so
it goes from LEDIT's source into LCARS's or into `file.fb`. A word of the kernel, or one typed, is
NOT FROM A BLOCK; a word of another program that is not loaded is NOT FOUND. When
several vocabularies have the word, in LCARS's blocks (10000 .. 19999) GUI's is taken, then those of
FORTH, COMPUTER and SYSTEM, then the newest vocabulary's. From a shadow block it goes to the
source. As with Find, changes must be written before another block comes on the screen.

**What a word does.** Ctrl-W shows the word under the cursor (or left of it) in a box over the half
of the text the cursor is not in. It finds the word as Ctrl-D does:

- One defined in the program on the screen, or LOADed from a block (LCARS's words, those of another
  program): the comment lines right above the definition, the line that defines it, and what its
  shadow block says. There a line at the left edge counts that starts with the word, or has it among
  the names before the stack comment or before two blanks; the lines below it that are indented belong
  to it. So a shadow block written like the ones here is what Ctrl-W shows of your own words.
- Any other: the blocks from 5400 have the kernel's words and those of `file.fb`, with the vocabulary, as
  `../../forth/reference.md`, and for Scheme blocks Scheme's names. A name in several vocabularies is
  shown for each. It takes 0.4 s. `make -C ../../forth words PORT=COM4` puts them on the card, once,
  and again after words were added.

A key or a click closes the box, or shows the next lines when it says MORE; ESC closes it. Nothing
in the block changes.

**Load.** Ctrl-L writes the block, when it was changed, and LOADs the program it belongs to: from
the last block at or before it that has the type APP (F7), without one from this block. The
program's output is on the text screen, and if it starts itself, it runs. Then a key or a click
goes back to LEDIT, the cursor and undo as they were. LEFT ON THE STACK tells of values the LOAD
left there.

With an error LEDIT comes back at once, shows the message and has the cursor on the word, in the
block it is in; Ctrl-O goes back to where Ctrl-L was used. Ctrl-C ends a program that hangs, also
as an error. An error in a string that is EVALUATEd shows only the block.

A program is never there twice: Ctrl-L first forgets what was LOADed of it before, and with it all
that was compiled after it, also words typed at the prompt. After an error all of it is
forgotten. After a LOAD without one the words are there, also at the prompt. LEDIT asks first when another
program was LOADed after it. It refuses when LCARS would go too: for a program LOADed before LCARS, and
for the blocks 10000 .. 19999 and those below 1024 when they are LOADed; then `COLD`, and LOAD anew. Memory a program
took from the FORTH heap stays taken until COLD.

**Load a Scheme program.** In a Scheme block Ctrl-L does the same with `(load u)`. The Scheme itself is
loaded first when it is not there: some seconds, once. Nothing is forgotten: a new
definition takes the place of the old one, also when the program's first block is guarded with `defined?`. After
an error the definitions before it are done, the others are as they were. The cursor is on
the variable, when the error is about one (`unbound variable: foo`), else at the
beginning of the outermost `( ... )` that failed: there is also where a `)` is missing. In the REPL (`SCHEME`)
all is there to try.

The Scheme's compiled procedures lie in the dictionary too. So Ctrl-L for a FORTH program that was LOADed before
them asks: SCHEME HAS CODE BEHIND IT: FORGET SCHEME? YES forgets the Scheme with all its
definitions; Ctrl-L in a Scheme block loads it again.

**Onto the PC.** What is written here is only on the card: `make -C ../../forth fetch PORT=COM4` puts the
edited blocks back into their `.fb` and `.scm` files (`../../forth/README.md`, Back from the board).
Do it before a file is sent from the PC again: that overwrites them.

**Replace.** Ctrl-R asks what to find and what to put there (nothing: the places are taken
out), then shows each place, from the cursor to the end of the block and on from its start: YES,
NO, ALL (this one and all that follow), ESC stops. With text marked it replaces all in the
marked text at once. A line that would get longer than 72 characters stays as it is; LEDIT
says how many DO NOT FIT. All of it is one step of undo.

As in TEDIT, what the mouse has marked is replaced by a character typed, and an arrow ends the
mark; Ctrl-B's mark stays while the cursor moves, any other key ends it.

Started from the FORTH prompt, LEDIT is the GUI's only screen (and the screen is blank
text after it, as after LCARS); typed into LCARS's console, it opens over LCARS and ESC
goes back to the console. Its words are in the vocabulary `LEDITOR`, `LEDIT` in FORTH.

## TEDIT: the text file editor

`tedit.fb`, blocks 12000 .. 12029: a text file of the card's file system
(`../../forth/README.md`), whole in memory, in the frame of LEDIT.

```
make send-tedit PORT=COM4       build/tedit.blk, then the terminal
> 12000 RECEIVE                 on the board: the blocks 12000 .. 12029
> 12000 LOAD                    loads it (LCARS and LEDIT too, not started, when not
                                loaded); not needed after 10000 LOAD
> TEDIT notes.txt               edits a file; a new one when it is not there
```

From a program: `S" notes.txt" EDIT-FILE`, or `S" notes.txt" 12 S" word" EDIT-AT`: in line 12 at that word. In LCARS: BROWSE, or `TEDIT name` in the
console.

| key | |
|---|---|
| F1 | undo, again: the change before that (typing in one go is one change) |
| Ctrl-Y | redo: what F1 took back, change by change (new; `CTL Y REDO` in the menu) |
| F2 | save |
| F3 | read the file again (with changes it asks first) |
| F4 F5 | find (small and capital letters alike), find the next; at the end it goes on from the start |
| F6 | the mark, on and off: what is between it and the cursor is marked |
| F7 F8 F9 | copy, cut, paste: the marked text, or the whole line when nothing is marked. The copy stays for the next file, and LEDIT has it too |
| Ctrl-B, Ctrl-C Ctrl-X Ctrl-V | LEDIT's keys for F6, F7 F8 F9 |
| Ctrl-Z, Ctrl-F Ctrl-G | LEDIT's keys for F1, F4 F5 |
| F10 | go to a line |
| F11 | save under another name, which is the file from then on |
| F12, ESC, an elbow | exit; with changes not saved a confirmation first |
| Ctrl-R | replace (below) |
| Ctrl-W | word wrap, on and off (below) |
| Delete, Backspace | a character, or the marked text |
| Enter | a new line; it starts below the text of the line before |
| Insert | insert / overwrite |
| arrows, Home, End, Page Up, Page Down | |
| the mouse | a click puts the cursor there (with F6's mark on it marks up to there); **dragging marks**, above and below the text it scrolls on; the wheel scrolls 3 lines |
| the scroll bar | on the right, when the file has more than 56 lines: drag it, or click beside its slider; the cursor stays where it is until the next key |

Text marked by dragging is copied, cut and deleted with the same keys as F6's; a
character, Enter or PASTE takes its place, and an arrow or a click ends the mark.

The top bar shows the path, red while there are changes not saved. The bottom bar: the
mode, the line and how many there are, the column, the characters, the ends of lines,
CHANGED, WRAP. A tab goes to the next multiple of 8.

**Replace**, Ctrl-R, asks what to find (small and capital letters alike) and what to put
there, as it is typed; nothing: the places are taken out. Then it shows each place, from
the cursor to the end and on from the start, and asks: YES, NO, ALL (this one and all that
follow), ESC stops. With text marked (F6 or the mouse) it replaces all in the marked text at
once. ALL is one step of undo, however many there are; 7000 places in 217 KB take 2 seconds.
In the fields of FIND and REPLACE the first character typed replaces what was there.

**Word wrap**, Ctrl-W: off, a long line goes out of sight on the right and the text moves to
the left with the cursor. On, a line of more than 69 columns is shown in several rows, broken
behind a blank (a longer word where the row is full). Only the display changes, nothing is
put into the file. The arrows, Home, End, the pages, the mouse and the wheel go by rows then;
LINE and COL in the bottom bar, F10 and F7 .. F9 without a mark still by the lines of the
file. The scroll bar counts bytes, not lines. It stays as it is for the next file, until
LCARS is loaded again.

**The file keeps its form.** In memory a character is one byte of Latin-1 and a line ends
with LF; SAVE writes what the file had:

| shown | the file |
|---|---|
| LATIN | a byte a character: not UTF-8, or a TXT or DOC with only ASCII so far |
| UTF-8 | UTF-8 whose characters are all in Latin-1 (the umlauts); a MD, UTF8, HTML, ... with only ASCII so far |
| RAW | UTF-8 with other characters (as the euro sign): these are shown as their bytes and stay as they are; only ASCII can be typed |
| LF, CRLF | the ends of the lines; a file with both keeps each CR (shown as a dot) |

SAVE writes a new file of the size needed in one row of blocks, and the old one stays
until the new one is complete, so an error or a power cut on the way leaves the old text.
A file with a byte 0 in it is refused (NOT A TEXT). The size is limited by the FORTH heap; 205 KB
open in 0.6 seconds.

The undo log is 64 KB: when it is full the oldest changes are forgotten, and a piece of more
than 32 KB taken out cannot be put back with F1 (after CUT: with PASTE).

**Redo**, Ctrl-Y, brings back all that F1 took away, one change at a time. Moving the cursor, marking, copying and
saving keep it; the next change to the text drops it. It has a log of its own of the same size, so the
same holds: more than 32 KB put in at once and undone does not come again with Ctrl-Y (PASTE has it).

LEDIT and TEDIT share their frame, the bars' text and fields and the pop-up for a number:
the words `L-EDIT EF-KEYS BAR-AT PART SEP FIELD FIELD#W LINE| NEW? ASK#` of LCARS (`10000 DOC`).

## MUSIC: the MP3 and WAV player

`player.fb`, blocks 13000 .. 13023. MUSIC in the main menu, or an MP3 or WAV file opened in FILES or
BROWSE, loads it the first time (with the decoder and the FFT, about a second); `MUSIC` starts it from FORTH too.

```
make mp3 PORT=COM4              in ../../forth: the decoder, then the terminal
> 5200 RECEIVE                  on the board
make fft PORT=COM4              the FFT
> 5300 RECEIVE
make send-player PORT=COM4      build/player.blk, then the terminal
> 13000 RECEIVE
> 13000 LOAD                    after LCARS; only needed for MUSIC at the prompt
```

Above is the current directory, only its directories, MP3 and WAV files, all sorted by name, the one playing YELLOW.
The columns are name, kind, type, bytes and TIME, the playing time (`-`: no sound found). An MP3's is read from each
file's begin, as the decoder does: the frames its first frame tells, else its bytes by its bits a second. The
rows shown get theirs one after the other, about 14 a second; while a file plays the sound comes first, so
in another directory it takes a second or two for each.
Enter or a double-click plays a file, then those behind it one after the other. Below are
title, performer and album (from the ID3 tag; without one the file's name), the rate, a bar drawn in pixels
with the time, the volume, and the spectrum of what is heard, in 16 bars.

| | |
|---|---|
| PLAY, Space | plays the selected file; while one plays the button is PAUSE, then RESUME: the file goes on where it was |
| Enter, a double-click | plays that file; on the one playing: pause, and on again |
| STOP, NEXT, PREV | |
| a click on the bar | goes on there |
| -10 S, +10 S, Left, Right | 10 seconds back, on |
| LOUDER, SOFTER, `+`, `-` | the volume, 0 to 199 %; 100 % is COLD's |
| Up, Down, Page Up, Page Down, Home, End, the wheel | select |
| Backspace | the directory above |
| BACK, ESC | ends it: the sound stops at once, then the page before is there again |

A task decodes into a ring of 1.3 seconds (256 KB of the FORTH heap, while the page is there). At
320 kbit/s decoding takes 91 % of the processor, so the ring fills slowly there. The tag's
letters outside ASCII are shown as `?`.

**WAV files** are all those that `PLAY` takes (8 to 32 bits, 1 to 8 channels, the first two heard). They
come in steps of about 1/20 s; the first 1,024 samples of each step go through the FFT
(`../../forth/source/fft.fb`), left as the real, right as the imaginary parts, so one FFT does for both. The
16 bars stand for the same frequencies as an MP3's and are as high (compared on the same song). This takes 44 % of the
processor at 44.1 kHz with 16 bits, 77 % at 96 kHz with 24 bits. At 192 kHz with 24 bits it is too much: the
sound has gaps. PLAYing from FORTH is as before, without a picture.

## ASTRO: the astronomy viewer

`skyview.fb`, blocks 19000 .. 19105. ASTRO in the main menu loads it the first time (0.6 s, 58 KB of the
dictionary, with the time for astronomy); `SKYVIEW` starts it from FORTH too.

```
make fixed PORT=COM4            in ../../forth: the fixed-point numbers, then the terminal
> 4900 RECEIVE                  on the board
make astro PORT=COM4            the time for astronomy
> 4950 RECEIVE
make send-skyview PORT=COM4     build/skyview.blk, then the terminal
> 19000 RECEIVE
> 19000 LOAD                    after LCARS; only needed for SKYVIEW at the prompt
make iss PORT=COM4              in ../../forth: the orbit of the ISS as it is now (block 19190)
```

![the sky of 2 January 2027, 22:00, Jupiter selected](preview-skyview.png)

- **The map** is the whole sky above the horizon, as seen lying on one's back with the head to the north: the
  zenith in the middle, the horizon at the edge, **east on the left** (until the map is turned: a click on N, E, S or W). The circles are at 30 and 60 degrees of
  altitude. 1041 stars (all down to magnitude 4.5, and those of the lines) in four colours, the 88 constellations with
  their lines, the sun, the moon, Mercury to Neptune. The sky is blue by day and darker in each twilight; the
  stars are shown by day too. The names on the map and the two panels on the right are in font 0, with small letters, the rest in the LCARS font.
- **Below it** is the altitude of what is selected, 0 to 90 degrees, in the 24 hours from the time shown,
  before the colour the sky has then: so one sees when it is up in the dark.
- **On the right above**: what is selected. Its distance (the moon: how much is lit, waxing or waning) or its
  magnitude; altitude and azimuth, with refraction and parallax; right ascension and declination of the date and
  of 2000; when it rises, is highest and sets next, in local time.
- **On the right below**: local time, UTC, sidereal time, Julian date, the place, the sun's altitude.

| | |
|---|---|
| a click on the map | selects the nearest (within 10 pixels; rather a bright one); zoomed, it moves into the middle |
| a click on N, E, S or W | turns the map, so that this direction is at the bottom: as one sees the sky when facing it. It stays so until COLD |
| the mouse wheel | zooms in and out: 1.5, 2, 3, 4, 6, 8 times, then each step twice the one before, up to 8192 times, **what is selected in the middle** |
| NOW, Home | the clock's time, and on with it: the values each second, the map each minute |
| + HOUR, - HOUR, + DAY, - DAY | another time; it stands still then |
| Left, Right; Page Up, Page Down | 10 minutes; a day back, on |
| DATE | asks for a local time: `2026-08-12 19:15`; what is left out is 0 |
| NEXT | the time goes to the next appearance of the ISS or Tiangong when it is selected, and runs on from there; for all else to when it rises next. NOW comes back |
| PLANETS | a list: sun, moon, Mercury .. Neptune |
| OBJECTS | a list: the ISS, Tiangong |
| FIND | a planet, a star, a constellation (its brightest star), a planet's moon, a station (`iss`, `tiangong`) or one of Messier's objects (`m31`, `orion nebula`); the begin of the name is enough |
| OPTIONS | what the map shows, with boxes to tick (below); again: the pane closes |
| PLACE | asks for latitude, longitude (degrees, south and west negative), height (m) and time zone (minutes before UTC): `47.2 7.4 430 60` |
| BACK, ESC | the page before |

**Zoomed**, the map fills its part of the page; the number is on the left above. What is selected stays in the middle
when the time goes on, until it sets: when it is below the horizon, the zenith is in the middle. More stars get
their names (down to magnitude 3.1 from 6 times on), not more stars. ASTRO starts with the whole sky.

![Jupiter in the middle, 3 times](preview-skyview-zoom.png)

**The discs.** Sun, moon and planets are dots until their true size on the map is larger; then they are drawn as
large as they are, lit by the sun from the right side: the moon from 16 to 32 times on (its dot shows the phase
already), Jupiter and Venus from some 500 times on. **Saturn's rings** show from 1024 times on: C, B and A with
Cassini's gap, as open and as tilted as they are at the time shown, the nearer half before the globe. At 8192
times an arc second is 3 to 7 pixels. The planets have no markings. Solar eclipses can be seen too
(the moon is then before the sun), but the moon's place is up to 6 arc minutes wrong, a fifth of its width: when and how
deep an eclipse is, is only roughly right.

![Saturn on 2 January 2027, 8192 times](preview-skyview-saturn.png)

**The moons** a telescope shows, down to magnitude 15: Phobos and Deimos; Io, Europa, Ganymede and Callisto; Mimas,
Enceladus, Tethys, Dione, Rhea, Titan, Hyperion and Iapetus; Ariel, Umbriel, Titania and Oberon; Triton. Each one
shows when the zoom is large enough to part it from its planet (its orbit 12 pixels wide to each side), and with its
name from 40 pixels on: Callisto and Iapetus first, Phobos last. A moon behind its planet is hidden, one before it is seen on it; the light's time to
the earth is taken into account. The planet's shadow is not: a moon in it is drawn all the same.
A moon is selected by a click on it or with FIND (`titan`), and then stays in the middle when zoomed. The panel shows its planet,
its distance from the earth and how far it is from its planet, in arc seconds. While the zoom does not part the two yet, the mark is round the planet.
From 1950 to 2050 they are right to about 0.5 arc seconds beside their planet (Mimas, Hyperion and Iapetus 1.5), compared with JPL's Horizons;
long before or after it less so.

![Saturn's moons, 1024 times](preview-skyview-moons.png)

**OPTIONS** opens a pane in place of what is selected, on the right above, with five boxes: **Messier** (his objects), **Planets** (Mercury to Neptune and
their moons; sun and moon always stay), **Names** (of stars, planets, moons, Messier's objects), **Constellation lines**, **Constellation names**. A click on a
box or its text, or the keys 1 .. 5, ticks it, and the map changes at once. OPTIONS again, or selecting something, closes the pane. What
is selected is shown even if its kind is not. All boxes are ticked at the start; the choice is kept until COLD.

![OPTIONS, and Messier's brightest objects](preview-skyview-options.png)

**Messier's objects**, all 110, have the signs of star maps: open cluster dotted, globular cluster a circle with a cross, galaxy an
oval, nebula a square, the few others four corners. The whole sky shows those down to magnitude 5.0; each step of the zoom 0.8 more, all of them from 32 times on.
Zoomed, a dotted ring is as wide as the object is (its larger width: a galaxy's real shape is not round). The panel
has its name, kind, magnitude and width in arc minutes. Where two are on the same spot only the brighter one shows (or the one selected), until the zoom parts them.

![M43 and M42, the Orion Nebula, 128 times](preview-skyview-messier.png)

**The space stations.** OBJECTS (or FIND `iss`, `tiangong`) selects the ISS or Tiangong, the Chinese one; what follows holds for both. The panel shows whether it is in sunlight, how far away
it is, where it stands, and its **next appearance**: date, when it appears, is highest and is gone (local time), each with altitude
and direction. Its way over the sky is a yellow line on the map, with the time it begins; in the chart below the map a line marks the appearance when it
is within 24 hours. While it is above the horizon it is on the map in its mark, **moved each second**, yellow when it can
be seen, grey when not; zoomed, it stays in the middle. NEXT goes to its next appearance, and the clock runs on from there, so that
one can watch it beforehand; pressed again, to the one after that.

An appearance is when the ISS is 10 degrees high or more, lit by the sun, and the sun is 6 degrees or more below the
horizon here. It looks 20 days ahead (2 seconds for 8 days); there are weeks without any.

![The ISS on its way](preview-skyview-iss.png)

**Its orbit must be fetched anew**: the station is pushed and braked, and the board has no network. `make iss PORT=COM4` in `../../forth`
(with the terminal closed) fetches it from [CelesTrak](https://celestrak.org) and writes it to block 19190, with Tiangong's; no COLD is needed, selecting a station (or NEXT) reads
it. The panel says how old it is at the time shown. Compared with JPL's Horizons, a fresh one is right to 1 km and 0.1 degrees for 4 days (the
time to a second or so); after one or two weeks it can be minutes wrong. The board's clock must be right, too: in a second the ISS moves up to a degree.

**The place.** It is that of FORTH's `LATITUDE LONGITUDE HEIGHT ZONE`. When the first two are 0 as the viewer is
loaded, the word `HOME` (block 19002) sets 47° 12' N, 7° 24' E, 430 m, 60 minutes: change the numbers there (LEDIT)
for another place for good. What PLACE sets is gone after COLD. **In summer time ZONE must be 120**, when the
board's clock shows summer time: nothing does that by itself.

**How right it is.** Compared with JPL's Horizons for 1950 to 2050: sun and planets to 1 to 3 arc minutes, the
moon to 6 (Schlyter's orbits with the largest disturbances). The stars are those of 2000 with the precession,
without their own motion. Rising and setting are for a level horizon. `make test-sky` in `../../forth` tests it
on the PC (`../../forth/tools/skytest.py`). All of it is drawn in 0.2 s.

The stars and the lines are from [d3-celestial](https://github.com/ofrohn/d3-celestial) by Olaf Frohn (BSD
licence, its text in the shadow block of the first "SKYVIEW: data"); `../../forth/tools/skydata.py` makes the blocks of them, and `deepdata.py` there that of Messier's objects, from the same source. The moons'
orbits are fitted to places from JPL's [Horizons](https://ssd.jpl.nasa.gov/horizons/) by `../../forth/tools/moondata.py`.

## Not yet


- SYSTEM and FORTH's output with whole words in the narrow panes (only `P-WORDS`
  wraps at the words' ends)
- a program of its own in each pane, and a way to choose the pane the keys go to
- the status in the layouts single, mirrored and side (they have no place for it)
- fonts of other sizes in the bars
