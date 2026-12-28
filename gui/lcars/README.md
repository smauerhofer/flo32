# LCARS: a GUI for the flo32 FORTH

Frames of bars and elbows around one or two panes of text or graphics, in seven
layouts; menus in the vertical bars; three pop-ups; a FORTH console in a pane. The
keyboard and the mouse alike. All of it is FORTH: `lcars.fb`, source blocks from
10000, its words in the vocabulary `GUI`. It needs the vocabulary FILE (the
directories, `../../forth/source/file.fb`), which COLD loads from the card.

```
(make card in ../../forth puts LCARS and LEDIT onto the card with everything else)

make send PORT=COM4        build/lcars.blk (rename Makefile.txt to Makefile first),
                           then the terminal
> 10000 RECEIVE            on the board: the blocks 10000 .. 10047
> 10000 LOAD               loads it and starts it (once loaded: only starts it)
> LCARS                    starts it again
```

It uses the kernel's two GUI globals (`../../forth/memory.md`, the globals):
`GUI-CODE` is 1 (`LCARS-CODE`) while LCARS runs and 0 again when it ends, and LCARS
does not start while it is not 0 (no GUI starts twice); the LOAD puts `LCARS`'s xt
into `GUI-XT`, so `GUI-XT @ EXECUTE` starts it again (the GUI loaded last). A
program that takes the whole screen asks `GUI-CODE @` first (Chess refuses to start
inside LCARS's console).

![the seven layouts](preview-layouts.png)

![the pop-ups and the console](preview-popups.png)

(The pictures are drawn on the PC, by the same code, from the text, the pixels
and the palette it leaves.)

## Using it

| | keyboard | mouse |
|---|---|---|
| a menu item | F1 .. F12 (the items in order), Up / Down and Enter, or its first letter (two items with it: the letter selects the next of them, Enter runs it) | a click on it |
| back, and out at the top | ESC | a click on an elbow |
| a confirmation | Left, Right, Tab and Enter; Y, N; ESC cancels | a click on a button |
| a pop-up menu | Up, Down, Enter, a letter; ESC: none | a click on a label; elsewhere: none |

The main menu: **SYSTEM** (the processor, the memory: the dictionary, the FORTH heap
and the Lisp heap, the date and time, how long it runs, the temperature of the RTC
board's DS3231 in degrees Celsius, the card, the tasks; the time, the seconds up and
the temperature are new each second while SYSTEM is shown),
**BROWSE** (the directories), **FILES** (`DIR`), **FORTH** (the console), **LAYOUT**
(a pop-up menu of the seven), **SCAN** (graphics in a pane), **EXIT** (a
confirmation). The layouts with two menus have a second one: TIME (a status
message), CLEAR, SCAN.

BROWSE shows the current directory: its path, then `..` (the directory above; not in
the root), the directories, then the files, each with its kind and length.
Directories are PEACH, apps MINT, the other files LAVENDER. Up, Down, Page Up, Page
Down, Home, End and a letter select; Enter or a click opens: `..` goes up (Backspace
too), a directory goes in, an **app** (kind 2) is loaded: the GUI ends and the app's
first block is `LOAD`ed. An app that says `GUI-AGAIN` while it is loaded gets LCARS
back when it ends (Rim Patrol does: `[DEFINED] GUI-AGAIN [IF] GUI-AGAIN [THEN]` is its
first line); after the others FORTH's prompt comes. Another file gives a status message. Its menu: OPEN, UP,
ROOT, BACK. The current directory changes with it (`DIR`, `CD` see it). In the
layouts with two panes the second one shows the selected entry: kind, format, first
block, blocks, bytes; the status the number of entries.

The console: type a line, Enter runs it (`EVALUATE`); what FORTH prints goes into the
pane, then `ok` or the error, and the stack's depth in the status. Up gives the last
line again. Its menu: CLEAR, WORDS, ORDER, STACK (`.S`), BACK. The stack is FORTH's
own: what a line leaves on it is there after the GUI too.

When it ends, the screen is all text and blank, the text window all 60 rows, the
cursor at the top; the palette and the mouse are as they were. What was on the screen
before is not kept.

## How it is drawn

- **The bars and the elbows are graphics blocks**, their text drawn into the pixels
  from font 4, the LCARS font (copied once into memory: the font RAM is slow to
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
  lie inside, and is drawn in that share of its colour. The GUI puts its 8 colours
  into the palette in 8 shades each, 16 + 8 c + s, the shades towards black
  (the start palette's dark colours, `$10` .. `$4F`); the entries are as at the start
  again when it ends.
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

| `G-LAYOUT` | name | panes | menus | title | status |
|---|---|---|---|---|---|
| 0 | single | 1 | left | top bar, right | - |
| 1 | stacked | 2 (upper, lower) | left of each | upper bar, right | lower bar, right |
| 2 | open | 1 | left, upper part | top bar, right | bottom bar, right |
| 3 | mirrored | 1 | right | top bar, left | - |
| 4 | paired | 1 | left | top bar, middle | bottom bar, middle |
| 5 | side | 2 (left, right) | beside each | right top bar, right | - |
| 6 | closed | 1 | left | top bar, left | bottom bar, left half |

## A program of its own

A screen is a record: menu A, menu B (0: none), the handler of the other keys, the
init that fills the panes, the title, the status. `GUI-RUN` shows it at the top;
inside the GUI a menu item can show another with `SCREEN-RUN` (ESC comes back).

```
ALSO GUI
: HELLO  0 PANE  S" HELLO" HEAD  S" A PROGRAM OF ITS OWN" P-TYPE ;
: SAY  S" HI THERE" MESSAGE ;
: SURE  S" REALLY?" CONFIRM? IF BACK THEN ;
MENU M-MINE  ' SAY ITEM" SAY"  ' SURE ITEM" QUIT"  END-MENU
M-MINE 0 ' MENU-KEYS ' HELLO SCREEN S-MINE  TEXT" MINE"  TEXT" READY"
PREVIOUS
ALSO GUI S-MINE GUI-RUN PREVIOUS
```

| word | stack | what |
|---|---|---|
| `MENU` `ITEM"` `END-MENU` | | a menu: `MENU name  xt ITEM" LABEL" ...  END-MENU` (15 characters a label) |
| `SCREEN` `TEXT"` | ( ma mb handler init "name" -- ) | a screen, then its title and its status |
| `FIXED` | ( xt scr -- ) | the screen gets a layout of its own (xt draws it), not `G-LAYOUT`'s |
| `G-BACK` | ( -- a ) | what ESC and a click on an elbow do: `BACK`; a screen's init can put its own xt there |
| `GUI-RUN` | ( scr -- ) | the GUI with scr at the top (`LCARS` is `S-MAIN GUI-RUN`) |
| `SCREEN-RUN` | ( scr -- ) | another screen, from inside the GUI; the one before it again after |
| `BACK` | ( -- ) | leave the screen |
| `G-TICK` | ( -- a ) | an xt `EVENT` runs while it waits (SYSTEM's clock); 0 none; a new page of pane 0 ends it |
| `G-QUIT` `G-RUN` | ( -- a ) | TRUE: leave all screens at once; a block to `LOAD` after the GUI (0: none) |
| `MENU-KEYS` | ( x -- ) | the handler of a menu (Up, Down, Enter, letters) |
| `G-LAYOUT` | ( -- a ) | the layout, 0 .. 6; `REDRAW` draws the screen anew |
| `PANE` `#PANES` | ( n -- ), ( -- a ) | the pane to write in, how many the layout has |
| `P-EMIT` `P-TYPE` `P-CR` `P-.` `P-PAGE` | | as `EMIT TYPE CR . PAGE`, into the pane |
| `P-INK!` | ( c -- ) | the colour of the text from now on (0 .. 7) |
| `HEAD` | ( a n -- ) | the pane blank, a heading |
| `P-TEXT` `P-GRAPHIC` | ( -- ) | the pane's blocks text or graphics, blank |
| `P-PX0` `P-PW` `P-PH` | ( -- x y ), ( -- w ), ( -- h ) | the pane in pixels, for `P! P-LINE G-RECT ...` |
| `CAPTURE` | ( xt -- code ) | runs xt, what it prints into the pane; the error's code (0: none) |
| `MESSAGE` | ( a n -- ) | the status message: 3 seconds, or to the next key or click |
| `CONFIRM?` | ( a n -- f ) | CANCEL or CONFIRM |
| `POPUP` | ( m x y -- i ) | a pop-up menu of m's labels: the one chosen, -1 none |
| `STATUS!` | ( a n -- ) | a new status |
| `T-LINES` `S-LINES` | ( -- a ) | the black lines beside the title, the status: 0 none, 1 before, 2 after, 3 both |
| `SHADE` `FULL` | ( c level -- n ), ( c -- n ) | a colour's palette number: level 0 .. 8, full |
| `ORANGE LAVENDER PINK MINT PEACH BLUE RED YELLOW` | ( -- c ) | the colours, 0 .. 7 |

The shadow blocks (10001, 10003, ...) say what each word does: `10000 DOC`, or F10 in
the editor.

## LEDIT: the block editor

`ledit.fb`, blocks 11000 .. 11011: EDIT in an LCARS frame. The same block on the whole
screen (the 72 x 56 characters all shown), the same keys and the same words underneath
(the vocabulary EDITOR: `ED-BUF ED-LOAD ED-SAVE ED-TEXT-KEY ...`); only the screen and
the questions for a number are its own.

```
make send-ledit PORT=COM4       build/ledit.blk, then the terminal
> 11000 RECEIVE                 on the board: the blocks 11000 .. 11011
> 11000 LOAD                    loads it (LCARS too, not started, when it is not
                                loaded) and edits block SCR (1024 below 1024);
                                once loaded it only edits
> 1030 LEDIT                    edits block 1030
```

The text is as far right as it goes (x 64 .. 639). The top bar: the block and its
title; it turns red while there are changes not written. The bottom bar: INSERT /
OVERWRITE, the line and the column, NEXT and the block `LOAD` goes on with, the type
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
| Insert | insert / overwrite |

Started from the FORTH prompt, LEDIT is the GUI's only screen (and the screen is blank
text after it, as after LCARS); typed into LCARS's console, it opens over LCARS and ESC
goes back to the console. Its words are in the vocabulary `LEDITOR`, `LEDIT` in FORTH.

## Not yet

- words wrapped at their ends in a pane (now a line goes on at any character)
- the mouse's wheel, dragging, a scroll bar
- the status in the layouts single, mirrored and side (they have no place for it)
- fonts of other sizes in the bars
