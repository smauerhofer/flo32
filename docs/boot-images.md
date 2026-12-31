# Putting the bitstream and the kernel on the board, and taking them off

Two things go onto the board: the **FPGA bitstream** (`computer/build/top.fs`, the
hardware) and the **FORTH kernel** (`forth/build/forth.img`, the operating system).
Each can go to a place that is gone at power-off or to one that stays. All commands
are for the MinGW64 shell, from the repository's folder (`/c/Users/stef/source/flo32`).

## Where they can be

| what | where | how | stays at power-off | made by |
|---|---|---|---|---|
| bitstream | the FPGA's SRAM | `make flash` (in `computer`) | no | `make board` |
| bitstream | the SPI flash at `$000000` | `make burn` (in `computer`) | yes: loaded at every power-on | `make board` |
| kernel | the SPI flash at `$400000` | `make burn` (in `forth`) or `make os-burn` (in `computer`) | yes | `make` (in `forth`) |
| kernel | the SD card, range `BOOT` (FORTH's block 1 on, the card's block 8 on) | `make install PORT=COM4` (in `forth`), then `INSTALL` on the board | yes | `make` (in `forth`) |
| kernel | the SDRAM, sent over the serial port | `make boot-serial PORT=COM4` (in `forth`), `make os-send` (in `computer`) | no | `make` (in `forth`) |

The flash holds both: the bitstream from `$000000`, the kernel from `$400000` (8 MB in
all). `make burn` in `computer` and `make burn` in `forth` write different things!

## A new board and a new card, in one command

```bash
cd forth
make card                    # PORT=COM4 is the default; give another if Windows chose one
```

The bitstream goes into the flash at `$000000`; then, over the serial port, the
kernel, `S" flo32" NEW-VOLUME`, `INSTALL` (the kernel onto the card, never into the
flash), the fonts, the system blocks (`source/file.fb`), every app of `source/` and
the GUI (LCARS at 10000, LEDIT at 11000, TEDIT at 12000, the MP3 and WAV player at 13000, from `../gui/lcars`), each at its block, with
the two slideshows' fonts and pictures. The PC types the FORTH
words itself: nothing to type on the board. At the end the board is started again
and must boot from the card (`sd card: loading ...`); then the directories `games` and
`apps` are made, with an entry for each program (`make dirs` does only that, on a card in
use). About 5 minutes, at 115200 baud.

`VOLUME=name` names the card (8 letters; default flo32), `BURN=0` leaves the flash
alone, `SLIDES=0` leaves out the slideshows' fonts and pictures (they need Pillow,
and the pictures the web once). The list is `CARD` in `forth/Makefile`;
`tools/card.py` does it. Only one board plugged in.

**A board with an older flo32 (or mp32)** takes the same command, to bring
everything up to date. The flash gets the new bitstream, and a kernel at `$400000`
is made void (its header), so the card's kernel is booted. When the card boots an
older kernel, that one installs the new kernel once and the board starts again; the
new kernel then does the rest (`NEW-VOLUME`, its ranges, the apps). When the card
has a startup block (an app or the LCARS GUI at every reset, which takes the keys), the
app is ended with ESC and the startup block removed (`0 STARTUP`). Invaders and Barrel
Climb do not see an ESC from the serial port: press ESC on the board's keyboard, or run
it again and hold S2 until the prompt `> ` is there. `NEW-VOLUME` writes block 0 anew: the old
ranges and the startup block are gone (`1024 STARTUP` again afterwards); the other
blocks are overwritten where the apps go, the rest stays as it was.

## The order the boot loader looks in

After reset (and S1), the boot loader in the bitstream takes the **first** place that
holds an image with a good header:

1. the SPI flash at `$400000`
2. the SD card (range `BOOT`)
3. the serial port (`serial port: send the image`, it waits)

**S2 held** while the board starts passes over the flash and the card: the kernel
comes over the serial port. That is the way out of a bad kernel in the flash or on the
card.

So a kernel in the flash wins over the card: once one is burnt, a new `INSTALL` onto
the card is not booted until the flash's image is erased (below). The first lines on
the screen and the serial port say which place was taken:

```
flo32 boot
flash: no image
sd card: loading 00029E68 bytes to 00000000 ..ok, start at 00000000
```

## Keep the last good ones

`make clean` empties `build/`, so keep a copy of what works before you burn or install
something new, outside the repository (or anywhere `make clean` does not reach):

```bash
mkdir -p ~/flo32-saved
cp computer/build/top.fs   ~/flo32-saved/top-$(date +%Y%m%d-%H%M).fs
cp forth/build/forth.img   ~/flo32-saved/forth-$(date +%Y%m%d-%H%M).img
```

An older version can also be built again from git (see the end).

## The FPGA bitstream

**Try it (until power-off):**

```bash
cd computer
make clean && make board     # build/top.fs; check build/pnr.log: placed, cpu_clk >= 42 MHz
make flash
```

Power off and on, and the bitstream in the flash comes back: nothing to undo.

**Make it stay:**

```bash
cd computer
make burn                    # build/top.fs into the flash at $000000
```

**Undo a burn:** burn the bitstream you had before. From a saved copy:

```bash
openFPGALoader -b tangnano20k -f ~/flo32-saved/top-YYYYMMDD-HHMM.fs
```

or build the old version again (see the end) and `make burn`. There is no other copy on
the board: without a saved or rebuilt `top.fs` the old bitstream is gone. While the
flash holds a bitstream that does not work, `make flash` still loads a good one into
the SRAM (the board is never lost: the USB programmer does not depend on the bitstream).

## The FORTH kernel

**Try it without touching the flash or the card:** boot it over the serial port, with
**S2 held** while the board starts (so a kernel in the flash or on the card is passed
over):

```bash
cd forth
make
make boot-serial PORT=COM4   # loads the bitstream too (as make flash), then sends forth.img
```

A reset (without S2) or a power-off brings back the kernel from the flash or the card.

**Make it stay, on the SD card** (the usual place):

```bash
cd forth
make
make install PORT=COM4       # a terminal; type INSTALL on the board (keyboard or terminal)
```

The board says `send the image`, takes it, and answers `installed from block 1 on:
reset to boot it`. Then reset.

**Undo an install on the card:** install the kernel you had before; the card holds one
kernel, the last one installed. From a saved copy:

```bash
cd forth
make term PORT=COM4 SEND=$HOME/flo32-saved/forth-YYYYMMDD-HHMM.img   # then type INSTALL
```

If the kernel on the card does not start: hold S2 while the board starts, boot a good
kernel over the serial port (`make boot-serial PORT=COM4`), and `INSTALL` a good one
from there.

**Make it stay, in the flash:**

```bash
cd forth
make burn                    # build/forth.img into the flash at $400000
```

(the same as `make os-burn` in `computer`). From then on the flash's kernel is booted,
not the card's.

**Undo a burn of the kernel:** erase the image's header at `$400000` (4 KB of `$FF`).
The loader then says `flash: no image` and goes on to the card:

```bash
cd forth
head -c 4096 /dev/zero | tr '\0' '\377' > build/erase.bin
openFPGALoader -b tangnano20k --external-flash -o 0x400000 --file-type bin build/erase.bin
```

The bitstream at `$000000` is not touched. Reset, and check the first lines:
`flash: no image`, `sd card: loading ...`.

## An older version, built again from git

```bash
git log --oneline                       # find the commit that worked
git worktree add ../flo32-old <commit>  # that version in a folder of its own
cd ../flo32-old/computer && make board  # its bitstream: build/top.fs there
cd ../forth && make                     # its kernel: build/forth.img there
```

Then flash, burn or install from that folder as above. When done:

```bash
cd /c/Users/stef/source/flo32
git worktree remove ../flo32-old
```

(`toolchain/bin` must be there in the old folder too: `cd toolchain && make publish`
first, or copy it over.)
