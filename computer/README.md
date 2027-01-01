# The flo32 computer on the Tang Nano 20K

The whole computer: the processor (`../cpu`), its memory (block RAM, an 8 KB 2-way
cache, the 8 MB SDRAM inside the chip), a serial port, the microSD card, the SPI flash, the sound (the
board's MAX98357A and a speaker), a USB keyboard and mouse (through a CH9350L module)
and the picture (HDMI, 640 x 480), with a boot loader that loads the operating system
(FORTH, `../forth`).

```
make test       the boot loader, then the whole computer in simulation: it boots an
                image of the test bench's own from the flash, the card and the
                serial port
make board      build/top.fs for the board, the processor at 42 MHz (CPU_MHZ)
make board CPU_MHZ=63
                the same at 63 MHz: does not route yet (make clean first when
                switching: see The clock)
make board SEED=3
                the same with another seed of the placer: the routed cpu_clk moves by
                several MHz from seed to seed (51 .. 59 MHz in December 2026)
make seeds      several seeds at once (SEEDS="1 2 3 4"), keeps the fastest routed
                cpu_clk (best_seed.py), packs build/top.fs; make flash sends it
make flash      load it into the board (until power-off)
make burn       write it into the board's flash
make os-burn    write the operating system (OS_IMG, ../forth/build/forth.img) into
                the board's flash at $400000
make os-send PORT=/dev/ttyS3
                send OS_IMG over the serial port (COM4 is /dev/ttyS3)
make boot-serial PORT=/dev/ttyS3
                start the board again (the bitstream into it, as make flash) and
                boot OS_IMG over the serial port; shows what the board says until
                Ctrl-C
```

Rename `Makefile.txt` to `Makefile` first. The assembler, the linker and `flo32img`
come from `../toolchain/bin`.

## What is where

| file | what |
|---|---|
| `top.v` | the board: the clocks, reset, buttons, the interrupt inputs, the keyboard's wire, the HDMI serializers and pairs |
| `pll.v` | 126 MHz (HDMI), 25.2 MHz (pixels), 42 MHz (processor; the rPLL's `CLKOUTD3`, 126 / 3), or 63 MHz (`CLKOUTD`, 126 / 2) |
| `hdmi.v` | the three TMDS encoders as HDMI with the sound (preambles, guard bands, data islands with the audio, clock and InfoFrame packets), or as DVI |
| `computer.v` | the computer: processor, memory system, I/O decoder, devices, picture |
| `iodec.v` | the address map of the I/O devices, and the interrupt controller |
| `boot.s`, `boot.cfg` | the boot loader (in the 4 KB block RAM; its stacks in the SDRAM) and its linker configuration |
| `top.cst` | the pins |
| `computer_tb.v` | the whole computer in simulation, with the models of the SDRAM, the flash (`flash_model.v`) and the card (`../sdcard/sd_model.v`) |
| `raster.v`, `tmds.v`, `serializer.v` | copies of the book's (6502-gate-by-gate, chapter 23) |

## The clock

The processor, its memory and the I/O run on `cpu_clk`, **42 MHz** (126 / 3, the
display's rPLL's `CLKOUTD3`), in step with the 126 MHz of the HDMI serializers.
`make board CPU_MHZ=63` builds it at 63 MHz (126 / 2, `CLKOUTD`), but that does not
route yet: with the Windows OSS CAD Suite all six seeds placed and routed at 53.5 ..
58.5 MHz, the critical paths inside the processor's execute stage (see
`../cpu/cpu.md`, Timing). nextpnr checks cpu_clk at `CPU_MHZ` (`--freq`). Switching:
`make clean` first (the synthesis does not see a changed variable).

What counts time in ticks takes `CLK_MHZ` (`computer.v`), so it is the same at both:

| | 42 MHz | 63 MHz |
|---|---|---|
| serial ports, keyboard line (115,200 baud) | DIV 365 | DIV 547 |
| sound after reset | DIV 7, 46,875 Hz | DIV 10, 49,219 Hz |
| keyboard: a frame cut short, the keep-alive | 5 ms, 1 s | 4.16 ms, 1 s |
| timers' FREQ, the RTC's I2C | 42,000,000 | 63,000,000 |
| SD card: DIV 52 / 1 / 0 | 396 kHz / 10.5 / 21 MHz | 394 kHz / 10.5 / 15.75 MHz |
| SPI flash: DIV 0 (its READ goes up to 50 MHz) | 21 MHz | 31.5 MHz |
| the SDRAM's tRCD, tRP, tRC, refresh | in ticks from `CLK_MHZ` (`../cache/sdram.v`) | |

The programs need no change: the boot loader and FORTH write the same SD DIV values
(`../sdcard/sdcard.v` stretches the card's at 63 MHz, since DIV 0 would be 31.5 MHz, over
the card's 25 MHz), and FORTH takes every rate from FREQ (`CPU-HZ`, `UART1-BAUD`,
`SAMPLE-RATE`).

The SDRAM gets the inverted clock, its data taken 2 1/2 ticks after the READ (RD_LAT 3,
RD_NEG 1): at 42 MHz the data was there from about 12 ns after the SDRAM's edge (2 ticks
flickered, 3 came a word late), which puts 2 1/2 ticks at 63 MHz (39.7 ns) inside its
window too, on paper. If the SDRAM read wrong there, it would need its own clock
shifted in phase (`EXT_CLK` in `../cache/sdram.v`, the free rPLL). `../sdramtest` tries
this at 126 MHz, with the controller's option `IOREG` (registers in the pins' I/O cells),
which is off here.

The I/O decoder takes the request into registers first (`iodec.v`): an I/O access takes
a tick more than before 2026-12-12 (the board's registers 3 ticks from the request to
the answer).

## The address map

| address | what |
|---|---|
| `0000_0000 - 007F_FFFF` | SDRAM, 8 MB (through the cache; `0078_0000 - 007F_FFFF`, the screen, where the blitter works: writes go through, only the bytes written, and a read comes from the SDRAM, but for the line read last) |
| `0000_0000 - 0000_03FF` | the operating system's vector table (VEC after the boot loader): entry n at 4n |
| `0078_0000` | the screen's text: 60 rows of 80 words (code, font + LAYER << 4 + FLASH << 6 + BLINK << 7, paper, ink; LAYER: see the two layers); the code is the character, Latin-1 in font 0, a PET screen code in fonts 1 and 2 (see the fonts) |
| `0079_0000` | the screen's pixels: 480 lines of 640 bytes |
| `F000_0000 - F000_0FFF` | block RAM, 4 KB: the boot loader's code and read-only data (loaded with the FPGA; 2 block RAMs, 64 bits wide, a line in 2 reads: `../cpu/stage4/bram.v`) |
| `F000_0000 - F000_00BF` | its vector table (VEC after reset): entry n at `F000_0000 + 4n` (0 reset, 1 undefined opcode, the rest: "unexpected") |
| `FFFF_0000 - FFFF_0FFF` | the devices' registers, 256 bytes each (below) |
| `FFFF_1000 - FFFF_1FFF` | Ethernet's two windows |
| `FFFF_2000 - FFFF_2FFF` | the sound's sample memory, both banks (4 KB) |
| `FFFF_3000 - FFFF_3FFF` | free (reads 0) |
| `FFFF_4000 - FFFF_CFFF` | the video unit: sprite patterns, fonts 0 .. 7, registers |
| `FFFF_D000 - FFFF_FFFF` | free (reads 0) |
| `FFFF_0000` | serial port: +0 DATA, +4 STATUS, +8 DIV, +12 CTRL (`../uart/uart.v`) |
| `FFFF_0100` | the second serial port (RX pin 20, LED5's; TX pin 26; 3.3 V TTL): +0 DATA, +4 STATUS, +8 DIV, +12 CTRL (`../uart/uart.v` again, `uart1`) |
| `FFFF_0200` | the board: +0 reads 0 (no LEDS register: LED0 .. LED3's pins are the interrupt inputs, LED4's the RTC's SQW, LED5's the second serial port's RX), +4 BUTTONS (bit 0 S1, bit 1 S2), +8 TICKS, +12 CTRL (the buttons: bit 0 S1INT, 1 S1IE, 2 S2IE, 8 S1F, 9 S2F; see below) |
| `FFFF_0300` | sound: +0 DATA, +4 STATUS, +8 CTRL (bit 0 speaker, bit 4 HDMI, bit 5 stereo), +12 DIV, +16 TONE, +20 LEN, +24 BSTATUS, +28 BLEN, +32 READY, +36 VOL (left 15..0, right 31..16, $8000 = 1.0) (`../audio/audio.v`) |
| `FFFF_0400` | interrupt controller: +0 PENDING (read), +4 MASK, +8 NUMBER (read), +12 ISR (read) / EOI (write) (`../cpu/irqc.v`) |
| `FFFF_0500` | SPI flash: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE (`../sdcard/sdcard.v`: the card's SPI engine, shared, see there; 21 MHz) |
| `FFFF_0600` | keyboard and mouse: +0 STATUS, +4 KEYS0, +8 KEYS1, +12 MOUSE, +16 BUTTONS, +20 LEDS, +24 CTRL (`../keyboard/keyboard.v`) |
| `FFFF_0700` | two timers: +0 T0CTRL, +4 T0PERIOD, +8 T0COUNT, +16 T1CTRL, +20 T1PERIOD, +24 T1COUNT, +32 FREQ (`../timer/timer.v`) |
| `FFFF_0800` | Ethernet: +0 CTRL, +4 STATUS, +8 RXNEXT, +12 TXGO, +16 MACHI, +20 MACLO, +24 MDIO, +28 RXDROP, +32 RXBAD (`../net/eth.v`) |
| `FFFF_0900` | the real-time clock's I2C bus: +0 CMD, +4 STATUS (bit 0 SECF, 1 SQW, 2 BUSY, 3 NAK, 15..8 RX), +8 DIV, +12 SECS, +16 CTRL (bit 0 SECIE) (`../rtc/i2c.v`; see below) |
| `FFFF_0A00` | the four interrupt inputs on LED0 .. LED3's pins: +0 PINS, +4 FLAGS, +8 CTRL (`../extint/extint.v`; see below) |
| `FFFF_0B00` | microSD: +0 DATA, +4 DATA32, +8 CTRL, +12 DATA32LE; CTRL's bit 17: the block's CRC16 is wrong (`../sdcard/sdcard.v`) |
| `FFFF_0C00` | performance counters: +0 CTRL (bit 0 RUN, write bit 1 = clear), +4 TICKS, +8 STEPS, +12 MEMWAIT, +16 LUWAIT, +20 EMPTY, +24 JUMPS, +28 LOADS, +32 STORES, +36 FORWARDS, +40 SBWAIT (`../cpu/perf.v`, in `iodec.v`) |
| `FFFF_0D00` | the blitter: +0 SRC, +4 DST, +8 SIZE (bits 9..0 WIDTH, 25..16 HEIGHT), +12 STRIDE (bits 15..0 SSTRIDE, 31..16 DSTRIDE), +16 COLOUR, +20 CMD (write: start; bits 1..0 0 FILL, 1 COPY, 2 COPY-KEY; bit 2 IE), +24 ACK (write: clear DONE); a read of any: STATUS (bit 0 BUSY, 1 DONE, 2 IE, 3 always 1) (`../display/blitter.v`; see below) |
| `FFFF_1000 - FFFF_17FF` | Ethernet's receive window: the oldest frame kept, its status word at `1000`, the frame from `1004` (read only) |
| `FFFF_1800 - FFFF_1FFF` | Ethernet's send window: the frame to send next (write only) |
| `FFFF_2000 - FFFF_2FFF` | the sound's sample memory (write only), 512 samples a bank: stereo, bank 0 at `2000`, bank 1 at `2800`, a stereo sample a word (32-bit stores); mono, bank 0 at `2000`, bank 1 at `2400`, two to a word |
| `FFFF_4000 - FFFF_5FFF` | the sprites' patterns: 32 of 16 x 16 bytes, pattern p row r column c at `FFFF_4000 + 256 p + 16 r + c` (write only; `../display/sprites.v`) |
| `FFFF_6000 - FFFF_7FFF` | nothing: reads 0, writes ignored (patterns 32 .. 63 until 2026-12-15) |
| `FFFF_8000 - FFFF_BFFF` | the video unit's font RAM, fonts 0 .. 7 (2 KB each), font f at `FFFF_8000 + 2048 f`; after reset: 0 Latin-1, 1 PETSCII, 2 PETSCII text, 3 the book's font, 4 LCARS, 5 .. 7 blank, free for programs |
| `FFFF_C000 - FFFF_CFFF` | its registers: `C020` text_base, `C024` pixel_base, `C028` IRQ_LINE, `C02C` IRQ_CTRL, `C030` IRQ_STATUS, `C034` LINE, `C038` SCROLL (the text window: TOP, ROWS << 8, OFFSET << 16), `C03C` BLINK (RATE: frames shown, then hidden, 30 after reset, 0 no blinking; bit 8 HIDDEN, read only; a FLASH cell is inverted while HIDDEN is 0), `C040` SPR_CTRL, `C044` SPR_STATUS, `C048` SS_COLL, `C04C` SB_COLL (the sprites), `C400 - C7FF` palette (a word a colour, `AABBGGRR`: alpha, blue, green, red; write only), `C800 - C8FF` the sprite table (sprite n: POS at `C800 + 8n`, LOOK at `+4`) |
| `FFFF_D000 - FFFF_DFFF` | nothing: reads 0, writes ignored (the mode RAM, a bit for each 8 x 8 block, until 2026-12-22; now the LAYER in the text cell) |

## The two layers: text and graphics

Every 8 x 8 block of the screen has a character and 64 pixels. The character's word
says which of them show and which is in front: its LAYER, bits 13 .. 12 (bits 5 .. 4 of
the font byte; `../display/video.v`):

| LAYER | shows, front to back | for |
|---|---|---|
| 0 | ink, paper | text (what any character written the usual way is) |
| 1 | the pixel, solid whatever its alpha | graphics |
| 2 | the pixel, mixed with the ink or the paper by its alpha | graphics over a text |
| 3 | ink, the pixel, mixed with the paper by its alpha | letters over graphics |

The sprites are in front of all of it. A blinking character (bit 15) that is hidden
lets the graphics through in LAYER 3; a FLASH character (bit 14) changes its colour there,
not its shape. For the sprites' collisions with the background a pixel that is not 0
counts where there are graphics (LAYER 1 .. 3), a character's ink only in LAYER 0.

The video unit reads a row's text before the row's first line, and the pixels of its 8
lines only if one of its cells has a LAYER other than 0: plain text costs no pixels. The
LAYER belongs to the character, so it scrolls with the text window; the pixels stay.
Until 2026-12-22 a mode RAM of its own (at `FFFF_D000`, a bit a block, 1 block RAM) said
text or graphics; a kernel from before then shows no graphics on this bitstream, and
the other way round.

### The palette and the alpha

A palette entry is `$AABBGGRR`. The alpha says how much of a graphics pixel shows where
text is behind it (LAYER 2 and 3): 0 nothing (transparent), 255 all of it (solid):

    shown = behind + (pixel - behind) * a / 256     a = alpha + alpha[7], 0 .. 256

for red, green and blue each. Only the graphics' pixels use it: ink, paper and sprites
are solid (a sprite's transparent pixels are still its colour number 0). The alpha
belongs to the colour, so one store into the palette fades everything drawn in it.

At the start (`../display/tools/make_palette.py`, `palette0` in `boot.s`, FORTH's
`START-COLOUR`; until 2026-12-22 the C64's 16 colours, a 6 x 6 x 6 cube and 24 greys) the
number of the first 192 colours is `$VH`, the brightness V (0 .. 11) and the hue H:

| H | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | A | B | C | D | E | F |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hue | grey | red | vermilion | orange | yellow | lime | PET green | green | spring | cyan | sky | azure | blue | violet | magenta | rose |

- V 1 .. 7 goes from dark to the pure colour (`$71` pure red), V 8 .. 11 on towards
  white (`$B1` a pale red); the greys are 255 V / 11: `$B0` is white.
- V 0 would be 16 times black, so there the low digit is the alpha: `$00` transparent,
  `$01` .. `$0E` shadows, darker and darker, `$0F` solid black. All others are solid.
- `$C0` .. `$FF` are the 8 colours of the LCARS GUI (`../gui/lcars`) in 8 shades each,
  192 + 8 c + s, s 0 .. 7 from dark to the full colour: `$C7` orange, `$CF` lavender,
  `$D7` pink, `$DF` mint, `$E7` peach, `$EF` blue, `$F7` red, `$FF` yellow.

Until 2026-12-31 V went from 0 to 15 (`$A1` pure red, `$F0` white) and the GUI borrowed
`$10` .. `$4F`. An old number's hue digit stays, its brightness digit becomes:

| old | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | A | B | C | D | E | F |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| new | 0 | 1 | 2 | 2 | 3 | 4 | 5 | 5 | 6 | 6 | 7 | 8 | 9 | 9 | A | B |

The video unit reads the pixel's colour and the text's in the same tick, so it has the
palette twice (2 block RAMs, before 1), and mixes them in the next tick on three
MULT18X18. The picture is 10 ticks behind the raster (before 9): `DELAY` of `hdmi.v`,
which places the sound's packets, must be the same.

## The boot loader

`boot.s`, in the block RAM: the processor starts it after reset (and after S1). Its
code and read-only data (the messages, the palette) must fit into the 4 KB boot RAM
(December 2026: about 3.5 KB, `build/boot.map`); its stacks (512 bytes) are in the
SDRAM at `007F_FE00` (`STACKS` in `boot.s`: fixed addresses loaded with `LIT`, since
`LEA` is PC-relative, +-8 MB, and cannot reach the SDRAM from the boot RAM). The
linker writes `build/boot16.hex`, one 16-byte line per row; the Makefile splits each
line into two 8-byte rows for the block RAM (`build/boot.hex`, low half first). It
loads the operating system into the SDRAM and starts it, in four phases; the screen,
the serial port and the speaker say how far it got (the board's LEDs are gone):

| phase | what | says | sound | failed |
|---|---|---|---|---|
| 1 | initialize the processor: stacks, registers, screen | `flo32 boot` | a short beep (0.1 s) | |
| 2 | find a boot method: the first place with an image whose header is good | `flash: ...`, `sd card: ...`, `serial port: ...` | | `serial port: bad header`, 2 long beeps |
| 3 | load the operating system: copy it, check its sum | `loading ...`, a dot every 64 KB | | `read error` or `bad checksum`, 3 long beeps |
| 4 | jump to it | `ok, start at ...` | | |

A long beep is 0.5 s, one a second. After a failure the loader stops for good, silent
after its beeps, until S1 or a new bitstream starts it again.

The places it looks in phase 2, in this order:

1. **the SPI flash**, at `$400000` (`FLASH_IMAGE`; the bitstream is at 0, 8 MB in all)
2. **the microSD card**, from its block 8 (`SD_LBA`: FORTH's block 1, the range
   `BOOT`; FORTH's volume block is the card's blocks 0 .. 7): the raw card, no file
   system. SDHC, SDXC and SDSC cards; it starts the card at 396 kHz, then reads at
   21 MHz. It repeats CMD0 up to 50 times, 600
   bytes of clocks after each (0.6 s when there is no card): a card that a reset (S1) left
   in the middle of a read or a write must get to the end of its block first
3. **the serial port**: it says `serial port: send the image` and waits as long as it
   takes; whatever comes before the image's first word is skipped

**S2 held** when the loader starts (reset, S1): it passes over the flash and the card
(`S2: the flash and the card passed over`) and boots from the serial port, a way out
of a bad image there.

A place with no image, or one with a bad header, is passed over: the next one is
tried. Only the serial port, the last place, fails phase 2 (with a bad header). The
place with a good header is the boot method: if loading from it fails in phase 3
(`bad checksum`, `read error`), the loader stops; it does not try the next place.

It says what it does on the serial port (115,200 baud) and on the screen, e.g.

```
flo32 boot
flash: no image
sd card: loading 00000660 bytes to 00000000 ok, start at 00000000
```

(and `bad header`, `bad checksum`, `read error`, `no card`; a dot for every 64 KB).

The loader reads the card's blocks to their end (and their CRC) before it lets the
card go, also after `no image` or a `bad header`: a card deselected in the middle of
a block goes on sending it when it is selected again, and takes no command until it
is done (the OS would find it busy).

Loading from the serial port, the loader writes the `loading ...` line to the screen
while the image comes in and to the serial port only once it is all there (without
the dots): the board's USB serial bridge (the BL616) loses bytes to the PC while the
PC sends. The screen keeps what the loader wrote; FORTH goes on below it.

**COM4 silent for good?** The same chip loads and resets the FPGA (JTAG). When that
happens while the board is sending, its serial side stops, in both directions, and only
the USB cable out and in again brings it back: not a reset, not opening the port again,
not another baud rate (tried 2026-12-31). A long listing alone does no harm, nor does a
terminal closed in the middle of it. So `make flash`, `burn`, `os-burn`, `boot-serial`
and `make card` first make the board quiet: `boot_serial.py --hush` listens, and sends
Ctrl-C (FORTH's break) while something comes. If the board goes on sending they stop
before they load anything: press S1 (it does not go through the USB chip) and try again;
`make flash HUSH=` leaves the step out. Before an `openFPGALoader` typed by hand, stop a
running listing with Ctrl-C.
An undefined opcode, an exception or an interrupt in the loader itself: it says so on
the screen and the serial port, and stops.

### The image

`flo32img` (`../toolchain`) puts a header of 8 little-endian words in front of the
program (the linker's raw `bin` output, see `../forth/forth.cfg`):

| offset | word |
|---|---|
| +0 | the magic `mp32` (`$3233706D`): the project's old name, kept so that older images still boot |
| +4 | load: where the payload goes, 1 KB aligned (VEC = load) |
| +8 | size: the payload's bytes, a multiple of 4, not 0 |
| +12 | entry: where it starts (normally load: the reset entry of the vector table) |
| +16 | sum: the payload's words added up |
| +20, +24 | 0 |
| +28 | check: makes the eight words add up to 0 |

The loader checks the header (and that the payload ends below the screen, `$780000`,
and that entry is in it), copies the payload, adds its words up and compares. A bad
image is reported, and the next place is tried.

### Putting the image there

- **flash:** `make os-burn`, i.e. `openFPGALoader -b tangnano20k --external-flash -o
  0x400000 --file-type bin ../forth/build/forth.img`. The bitstream (`make burn`) stays at 0. The
  flash's pins (59 .. 62) belong to the FPGA only after configuration, and only with
  `gowin_pack --mspi_as_gpio` (in the Makefile). With Gowin's programmer: External
  Flash Mode, exFlash C Bin Erase, Program, address `0x400000`.
- **card:** FORTH puts it there (the card is FORTH's, it never goes into a PC):
  boot FORTH, type `INSTALL`, and `boot_serial.py --terminal-only --send
  <image>` sends the image when FORTH asks for it (`make install` in `../forth` for
  FORTH itself). It goes to the card's block 8 on (FORTH's range
  `BOOT`, `../forth/memory.md`).
- **serial port:** `make boot-serial PORT=/dev/ttyS3` (COM4) does it all: it loads
  the bitstream into the board (which starts the loader again), waits until the
  loader asks for the image, sends it and then shows what the board says (Ctrl-C to
  stop). It needs the flash empty at `$400000` and the card slot empty, so the loader
  gets to the serial port; no terminal program may have the port open. By hand:
  press S1, wait for `serial port: send the image`, then `make os-send
  PORT=/dev/ttyS3`, or from cmd: `mode COM4 BAUD=115200 PARITY=n DATA=8 STOP=1` and
  `copy /b ..\forth\build\forth.img COM4`. 1 MB takes about 90 s at 115,200 baud.

### The handover

With a good image the loader waits until the serial port has sent everything, then:
VEC = load, r1 = where it came from (1 the flash, 2 the card, 3 the serial port), r2 =
size, and it jumps to entry. E = 0, I = 0, and no device has its interrupt on. The
stacks (PSP, RSP) still point into the loader's, in the SDRAM at `007F_FE00 -
007F_FFFF` (the top of the screen's free part; an image ends below the screen, so
loading never overwrites them): the operating system sets up its own first, and the interrupts' stacks (iPSP, iRSP) before it sets E: a device's
handler runs on those (`../cpu/isa.md`, The interrupt stacks). Code that can be
interrupted must run below $8000_0000 (bit 31 of a return address is the I flag): the
loader in the boot RAM runs with E = 0. The loader does not clear the operating system's BSS. INTR 0 then starts the
operating system again (its entry 0), not the loader; S1 starts the loader.

Errors that should not happen in the loader (an undefined opcode, an exception, an
interrupt) are caught by its own vector table: it says so and stops.

## The operating system

The operating system is FORTH now: `../forth` (`forth.s`, built there into
`build/forth.img`, loaded by the loader like any image; see `../forth/README.md`).
`../forth`'s `make boot-serial` boots it over the serial port with the bitstream of
this directory and then gives a terminal (`boot_serial.py --terminal`).

## Interrupts

The interrupt controller (`../cpu/irqc.v`, in `iodec.v`) has 16 lines; line k is
vector 16 + k, and the lower the line, the higher its priority. Its request to the
processor (`irq`, `irq_num`) comes from registers, for timing; the lines themselves
also go to the processor (`irq_live`), which takes an interrupt only while its line
still asks (see `../cpu/cpu.md`, the interrupt controller):

| line | vector | device | how its handler serves it |
|------|--------|--------|---------------------------|
| 0 | 16 | the display's line interrupt | write 1 to IRQ_STATUS bit 0 |
| 1 | 17 | the display's frame interrupt | write 2 to IRQ_STATUS (bit 1) |
| 2 | 18 | the sound | fill the bank, write READY, clear DONE |
| 3 | 19 | timer 0, the fast one | write CTRL with F (bit 8, and OVR bit 9) set |
| 4 | 20 | Ethernet | take the frames (read the window, RXNEXT) until RXAVAIL is 0 (RXIE); write 4 to STATUS (TXDONE, TXIE) |
| 5 | 21 | the blitter: done (IE) | write ACK (+24) |
| 6 | 22 | the serial port (USB-C) | read the bytes (RXIE), or fill the queue (TXIE) |
| 7 | 23 | interrupt input 0 (pin 15) | write 1 to FLAGS bit 0 |
| 8 | 24 | the second serial port (pins 20, 26) | the same as line 6, its own registers |
| 9 | 25 | interrupt input 1 (pin 16) | write 2 to FLAGS (bit 1) |
| 10 | 26 | the keyboard and the mouse | read the reports (KIE: KEYS0, then KEYS1), or MOUSE (MIE) |
| 11 | 27 | interrupt input 2 (pin 17) | write 4 to FLAGS (bit 2) |
| 12 | 28 | timer 1, the slow one | the same, its CTRL |
| 13 | 29 | interrupt input 3 (pin 18) | write 8 to FLAGS (bit 3) |
| 14 | 30 | the buttons S1, S2 | write 1 to CTRL's S1F (bit 8) or S2F (bit 9) |
| 15 | 31 | the real-time clock: the DS3231's SQW fell (SECIE) | write 1 to STATUS bit 0 (SECF) |

The order follows how long each device can wait before something is lost: the line
interrupt a few us (the horizontal blank), the sound 0.7 ms (half its queue at 47
kHz), timer 0 1 ms, Ethernet about 1 ms (its 8 receive slots), the serial ports 5.5 ms
(64 bytes; the USB-C one, the console, before the second), the keyboard tens of ms,
the buttons a human's 100 ms, the RTC a second.

A line asks while its device's irq is 1. Each line is enabled on its own by its bit in
MASK (`FFFF_0404`; FORTH: `n IRQ-ON`, `n IRQ-OFF`), and each device has its own enable
too (RXIE, FIE, SECIE, ...). With its bit in MASK set it interrupts the
processor when E = 1, unless a line of the same or a higher priority is in service.
The handler runs on the interrupts' stacks (I = 1), saves every register it uses, and
ends with EOI (a write to +12) and RTI; a handler that sets E again in between can be
interrupted, but only by a more urgent line. See `../cpu/isa.md`, Interrupts and
exceptions.

The display: the line interrupt comes at the end of the visible pixels of line
IRQ_LINE (or of every line, with IRQ_CTRL bit 2), in time to change the palette or a
base for the next line in the horizontal blank (6.35 us); the frame interrupt at the
end of line 479, at the start of the vertical blank. Each has a flag in IRQ_STATUS
that holds it until the handler clears it. See `../display/video.v`. The sprites'
collision interrupt (SPR_CTRL bits 1 and 2, `../display/sprites.v`) comes on the
line interrupt's line 0 too: its handler reads IRQ_STATUS and SPR_STATUS.

## The sprites

32 sprites of 16 x 16 pixels over the text and the graphics (`../display/sprites.v`):
a colour number a pixel (0 transparent), flips and X2 / Y2 per sprite, 32 patterns
(until 2026-12-15 64; 4 block RAMs instead of 8),
sprite 0 in front. The sprite table is copied to the screen in line 522 (unless HOLD),
so a frame shows one table. Collisions sprite-sprite and sprite-background are
collected in SS_COLL and SB_COLL. In FORTH: `SPRITE`, `SPRITE-XY!`, `PATTERN`, `GRAB`,
`COLLISIONS`, ...; the mouse's pointer is sprite 0 (`MOUSE-ON`).

## The blitter

The blitter (`../display/blitter.v`, 2026-12-15) fills and copies rectangles of bytes
in the screen's region, `0078_0000 - 007F_FFFF`, by itself, while the processor goes on:

| CMD | operation | speed at 42 MHz, roughly |
|---|---|---|
| 0 | FILL: every byte from COLOUR (byte k of each aligned word: byte k of COLOUR) | 75 MB/s: the whole screen in 4 ms |
| 1 | COPY: SRC to DST, from and to any bytes; overlapping only with DST below SRC | 27 MB/s: a 16 x 16 tile in 15 us |
| 2 | COPY-KEY: the same, but a source byte 0 is not written (transparent, as a sprite's pixel 0) | the same |

A rectangle is HEIGHT rows (1 .. 1023) of WIDTH bytes (1 .. 1023), the destination's
rows DSTRIDE bytes apart, the source's SSTRIDE. Only the low 19 bits of SRC and DST
count. Its accesses to the SDRAM go after the processor's (`../cache/sdram.v`): the
processor waits at most one of them, under 20 ticks. A write to CMD while BUSY is
ignored, so are writes to the other registers; DONE stays until ACK or the next start,
and interrupts on line 5 while IE is set. The kernel leaves line 5 masked: FORTH polls
BUSY (`BLIT-WAIT`, `../forth/README.md`).

What the processor sees: the cache keeps no line of the region but the one read last, and
drops that when the blitter writes (`../cache/cache.v`), so a read after a blit sees what the blitter wrote; before it starts, the blitter lets
the cache write its pending line of the region (the write-combining buffer) out, so it
copies what the processor wrote. While it works, the processor must not write the
bytes it works on; anything else of the region it may read and write.

The free part of the region after the pixels, `007D_B000 - 007F_FFFF`, is the place
for tiles and pictures off the screen (`SPARE-RAM` in FORTH, `../forth/memory.md`).

`make board BLIT=0` leaves the blitter out: its registers read 0 (STATUS bit 3, "it is
there", too), line 5 stays quiet.

Its adders of addresses (the next row, the row's last byte, the source of a chunk,
SRC - DST) are on three ALU54Ds, the chip's 54-bit DSP adders, two 19-bit sums side by
side in one (2026-12-15).

## The buttons

CTRL, at `FFFF_020C` (in `iodec.v`), says what S1 and S2 do. After reset it is 0: S1
is the hardware reset, and neither button interrupts.

| bit | name | what |
|-----|------|------|
| 0 | S1INT | 0: S1 is the reset (held, it resets the whole computer; nothing switches that off but S1INT). 1: S1 is a button that can interrupt, and resets nothing |
| 1 | S1IE | S1 interrupts when pressed; only with S1INT = 1 (written with S1INT = 0, it stays 0) |
| 2 | S2IE | S2 interrupts when pressed |
| 8 | S1F | S1 was pressed (with S1INT = 1); write 1 to clear |
| 9 | S2F | S2 was pressed; write 1 to clear |

A press counts when the button has been down for 12.5 ms in a row (debounced), and
sets its flag whatever the enables say: clear the flags before enabling. The buttons'
irq is `(S1F & S1IE) | (S2F & S2IE)`, line 14 of the interrupt controller (vector 30).
BUTTONS (`FFFF_0204`) still shows both buttons as they are.

With S1INT = 1, S1 no longer starts the boot loader: only a reset of the FPGA (power,
a new bitstream) brings S1 back as the reset, unless the program writes S1INT = 0.

## The sound

The board's MAX98357A: a DAC and a 3 W amplifier for a 4 or 8 ohm speaker on its
2-pin header, fed with I2S (pins 51 `pa_en`, 54 `hp_din`, 55 `hp_ws`, 56 `hp_bck`).
`../audio/audio.v` sends it 16-bit samples at 46,875 Hz (the chip's 48 kHz; the
processor's 42 MHz / 896). The sound is stereo (left and right, 16 bits each); the
speaker gets the two mixed, (L + R) / 2, on both slots; HDMI gets them as they are.
Three sources, added, each channel on its own:

- the queue: samples written to DATA one by one (64 wait; the write waits while it is full;
  in a block RAM since 2026-12-15, before in LUT RAM)
- the sample memory: two banks of block RAM, 512 stereo samples each (two block RAMs
  of 512 x 32: the even and the odd samples). The sound plays a bank to its end (BLEN
  samples), then the other one by itself, while the program fills the one not playing
  and marks it READY. A bank lasts 10.7 ms at 48 kHz.
- the tone: a square wave from TONE and LEN, made in the hardware (the boot beep), on
  both channels

CTRL bit 5 (STEREO) says what a program writes. 0 (after reset), mono as before: DATA
bits 15..0 a sample for both channels; the sample memory two samples a word, bank 0 at
`FFFF_2000`, bank 1 at `FFFF_2400` (16-bit stores: one sample). 1, stereo: DATA a left
sample in bits 15..0 and a right one in bits 31..16; the sample memory one such pair a
word (32-bit stores only), bank 0 at `FFFF_2000`, bank 1 at `FFFF_2800`: both banks in
the address space, no banking.

512 stereo samples a bank, not 1024: 1024 took the chip's last two block RAMs (46 of
46), and the design no longer placed (nextpnr: "Unable to find legal placement").
(2026-12-13: the boot RAM went from 8 KB in 4 block RAMs to 4 KB in 2; 2026-12-15:
the sprites' patterns from 64 in 8 block RAMs to 32 in 4. The 2-way cache of
2026-12-15 needs none: it is in the same 5 block RAMs as before. Then three queues
went from LUT RAM into block RAMs, to free logic: the sound's sample queue (64 x 32)
and the receive queues of both serial ports (64 x 8; `../uart/fifo.v`, `BLOCK` = 1). A
16 x 4 LUT RAM cell takes most of a logic block's LUTs, and those 48 cells (of 85) do
not show in nextpnr's LUT4 count. So 43 of 46 are used now. On the build: LUT4
17,310 -> 16,882, ALU 2,650 -> 2,674 (LUT4 + ALU 19,960 -> 19,556, 94.3 %), RAM16SDP4
85 -> 37, `cpu_clk` routed 55.18 MHz. Tried and left: the HDMI
sound queue (8 x 35, 9 cells): its bypass costs about as many LUTs as it frees.)

CTRL bit 0 switches the amplifier on, bit 2 plays the banks. When a bank has been
played to its end, its DONE bit in BSTATUS goes to 1 and, with CTRL bit 3 (BIE), the
sound's irq: the handler fills that bank, writes READY and clears DONE. The irq is
line 2 of the interrupt controller: vector 18. All the registers are described in `audio.v`.
The volume (VOL, +36) scales the sum of the queue, the banks and the tone, left and right
each on one of the chip's 18 x 18 multipliers (two MULT18X18; the CPU's multiplier takes
four, its shifter four more, the picture's mixing three): 32768 is 1.0, from reset. FORTH: `GAIN! ( l r -- )`, `GAIN@`.
The FORTH kernel's handler (`irq_sound` in `../forth/forth.s`) refills the banks from a
ring in RAM: `SND-START`, `SND-PUT2`, `SND-WAIT`, `SND-STOP`, and `PLAY` for a file.

### Sound over HDMI

CTRL bit 4 (HDMI) sends the sound down the HDMI cable too, to the TV or the
monitor's speakers; CTRL bit 0 (ON) is still the board's speaker. So the sound goes to
the speaker, to HDMI, to both or to none (FORTH: `SPEAKER`, `HDMI`, `SOUND-TO`; COLD
picks HDMI, or the speaker while S2 is held).

With HDMI, `hdmi.v` sends the picture as HDMI instead of DVI, from the next vertical
blank: a video preamble and guard band before each line of pixels, and in each
horizontal blank a data island (TERC4 codes) with one or two packets:

| packet | when | what |
|---|---|---|
| audio sample | every line with samples | up to 4 stereo samples (left, right), IEC 60958, 16 bits, channel status 48 kHz, channels 1 and 2 |
| audio clock regeneration | every 32nd line | N = 6144, CTS = 25,200: 48 kHz from the 25.2 MHz pixel clock |
| AVI InfoFrame | line 500 | RGB, full range, 4:3, VIC 1 (640 x 480 at 60 Hz) |
| audio InfoFrame | line 502 | PCM, 2 channels |

HDMI wants a standard rate exactly, so with HDMI a sample is due 48,000 times a second,
by `hdmi.v`'s tick (25.2 MHz / 525), not by the I2S frame: 800 samples a frame. The
speaker keeps its own 46,875 Hz frames and plays the newest sample in each (one in
44 is left out; the pitch stays right). A DVI-only monitor (or an HDMI-to-DVI
adapter) shows the picture and ignores the sound; without bit 4 the picture is the
book's DVI.

## The timers

`../timer/timer.v`: two timers, the same but for their lines:
timer 0 (line 3, vector 19) for the fast events (e.g. every millisecond), timer 1
(line 12, vector 28) for the slow ones (e.g. every 100 ms). Each counts the
processor's ticks down from PERIOD - 1 to 0, sets its flag F, and starts again: an
event every PERIOD ticks exactly, however late its handler comes (a lost one sets
OVR). ONESHOT stops it after one. FREQ (+32) reads the ticks per second (42,000,000),
so a program gets 1 ms as FREQ / 1000 without knowing the clock. Each count is the
output register of an ALU54D, one of the chip's 54-bit DSP adders (2026-12-15: the
decrement, the reload with PERIOD - 1 and the write of COUNT are that one adder).

    T0PERIOD = FREQ / 1000      ; 1 ms
    T0CTRL   = 3                ; EN, IE; MASK bit 3 on, SETE
    handler: T0CTRL = $303 (clear F, OVR; EN, IE kept), EOI, RTI

## The interrupt inputs

LED0 .. LED3 are given up: their pins (15 .. 18, on the header) are four interrupt
inputs (`../extint/extint.v`, at `FFFF_0A00`), on lines 7, 9, 11 and 13 of the interrupt
controller (vectors 23, 25, 27, 29):

| input | pin | LED | line | vector |
|---|---|---|---|---|
| 0 | 15 | LED0 | 7 | 23 |
| 1 | 16 | LED1 | 9 | 25 |
| 2 | 17 | LED2 | 11 | 27 |
| 3 | 18 | LED3 | 13 | 29 |

3.3 V only. The board's LED and its resistor still go from 3V3 to each pin and hold it
at about 1.5 V alone, so drive the input both ways, or use the chip's weak pull-up
(on in `top.cst`) plus 4.7 k to 3V3 for an open-drain source. The LED lights while the
input is low.

| register | what |
|---|---|
| +0 PINS | read: bits 3..0 the inputs now (1 high) |
| +4 FLAGS | bit k: input k's event since it was cleared; write 1 to clear (a level: the flag follows it, a clear does nothing) |
| +8 CTRL | 4 bits per input, input k at bits 4k+3 .. 4k (input 0: 3..0, 1: 7..4, 2: 11..8, 3: 15..12) |

Each input's 4 bits in CTRL:

| bit | name | 0 | 1 |
|---|---|---|---|
| 4k | EN | no interrupt (the flag is still set: polling) | the flag interrupts |
| 4k+1 | LEVEL | an edge sets the flag (until cleared) | a level: the flag is 1 while the input is at it |
| 4k+2 | POL | a falling edge / while low | a rising edge / while high |
| 4k+3 | FILTER | as it is | debounced (two samples 12.5 ms apart agree), for switches and buttons |

After reset CTRL is 0: no interrupts, falling edges, no filter. Example: `$7351` gives
input 0 falling edge, input 1 rising edge, input 2 low level, input 3 high level, all
interrupting.

FORTH: `EXT@`, `EXT?`, `EXT-MODE`, `EXT-IRQ`, `EXT-FILTER`, `EXT-CTRL!`
(`../forth/editor.fs`); the kernel has no handler for them (polled).

## The real-time clock

A DS3231 module (Purecrea; an AT24C32 EEPROM on the same board) keeps the time on its
battery while the board is off. Both rows of holes are counted from the USB-C end
(Sipeed's datasheet v1.3, the pinout): SDA and SCL go to the row on the side of S2,
like the keyboard's; SQW and VCC to the row on the side of S1:

| module | board | hole |
|---|---|---|
| GND | GND | S2 row, 2 |
| VCC | **3V3** (never 5 V: its pull-ups go to VCC) | S1 row, 19 |
| SDA | pin 48 | S2 row, 10 |
| SCL | pin 49 | S2 row, 12 |
| SQW | pin 19 (LED4: it lights while SQW is low, half of each second) | S1 row, 17 |
| 32K | not connected | |

The module charges its coin cell through a resistor and a diode, made for an LIR2032:
with a CR2032 take that resistor (or the diode) off first.

`../rtc/i2c.v` is a byte-at-a-time I2C master (100 kHz after reset): a write to CMD
does a START, a byte (written or read, with its acknowledge) and a STOP, as its bits
say, while BUSY is 1. The DS3231 answers at `$68`, the EEPROM at `$57`. The DS3231's
SQW, set to 1 Hz, falls when its second begins: that sets SECF and counts SECS. With
CTRL.SECIE SECF interrupts: line 15 of the interrupt controller, vector 31 (the handler
clears SECF before its EOI). FORTH counts the clock's seconds by it (CLOCK-RTC), so the clock keeps the DS3231's
2 ppm and not the 27 MHz crystal's 50. The FORTH words: `../forth/editor.fs`
(RTC-LOAD, RTC@, RTC!, TIME!, DATE!, .RTC, EEC@, EEC!, ...).

## The PWM module

A PCA9685 module ("16-channel 12-bit PWM/servo driver", PCA9685PW) gives 16 PWM
outputs, for servos, LEDs or motor drivers. It goes on the real-time clock's I2C bus,
beside the DS3231: no pins of its own, nothing new in the Verilog. Its six pins (the
same on both ends of the module) go to the DS3231 module's four-pin end (VCC SDA SCL
GND, passed through to the board), or to the same holes as the DS3231's:

| module | board | |
|---|---|---|
| GND | GND | also the servos' supply's ground: one common ground |
| OE | not connected | pulled low on the module: the outputs on (high: all off) |
| SCL | pin 49 | with the DS3231's SCL |
| SDA | pin 48 | with the DS3231's SDA |
| VCC | **3V3** (never 5 V: its 10 k pull-ups go to VCC) | the chip's logic only |
| V+ | not to the board | the servos' power: 5 .. 6 V of its own, at the screw terminal |

Its 10 k pull-ups and the DS3231 module's 4.7 k together make about 3.2 k on SDA and
SCL: right for 100 and 400 kHz. The servos take their current from V+ only (a servo
pulls up to an ampere when it starts): never the board's 5 V for more than one small
servo, or the board resets.

It answers at `$40` (the jumpers A0 .. A5 open; A0 closed `$41`, ... up to `$7F`),
and to ALL CALL at `$70` until it is set up; the bus's others are `$57` (the EEPROM)
and `$68` (the DS3231). The FORTH words: `../forth/source/pwm.fb` on the card (blocks
1900 .., `1900 LOAD`): `PCA-INIT`, `PCA-HZ`, `PWM!`, `DUTY!`, `SERVO`, `SERVO-US`,
`SWEEP`, `.PCA`, `PCA-OFF`. The first LOAD starts the module, or says that there is none;
once loaded, another LOAD (or `RUN apps/PWM`) only shows its state (`.PCA`).

## The fonts

The font RAM holds 8 fonts (`FONT_BITS` = 3 in `computer.v`, 16 KB, 8 block RAMs).
The video unit starts with `../display/startfonts.hex` (`tools/make_startfonts.py`).
A cell's byte 1 picks the font (bits 2..0):

| font | what | the code byte |
|---|---|---|
| 0 | **Latin-1** (ISO 8859-1): ASCII and `$A0 - $FF` (£ © é ü ß ...); `$00 - $1F`, `$7F - $9F` blank | the character itself |
| 1 | PETSCII, the PET's graphics set: capitals and the 64 graphics characters | a PET screen code |
| 2 | PETSCII, the PET's text set: small letters and capitals | a PET screen code |
| 3 | the book's font (`../display/font.hex`): ASCII, `$80 - $FF` the same inverted | the character |
| 4 | **LCARS** (`../display/tools/lcars_font.py`): tall, narrow, heavy capitals after the Star Trek screens' type (5 x 7, upright strokes 2 pixels), the small letters as small capitals; `$80 - $8F` frame pieces (block, round bar ends, halves, a pill, an elbow's outer and inner corners); `$A0 - $FF` `$20 - $7F` inverted (a button's label in one cell) | the character |
| 5 .. 7 | blank: not assigned, free for programs (a game's own characters: the games use font 5); at `FFFF_8000 + 2048 f` like the others | as the program wants |

The PET's screen codes (fonts 1 and 2):

| code | font 1 | font 2 |
|---|---|---|
| `$00 - $1F` | @ A .. Z [ £ ] ↑ ← | @ a .. z [ £ ] ↑ ← |
| `$20 - $3F` | space ! " # ... 0 .. 9 : ; < = > ? (as ASCII) | the same |
| `$40 - $7F` | the 64 graphics characters: lines, corners, blocks, card suits, circles, π, checkerboards | `$41 - $5A` A .. Z; `$5E $5F $69 $7A` a checkerboard, two striped triangles, a check mark; the rest as font 1 |
| `$80 - $FF` | the same, inverted: reverse video | the same, inverted |

The boot loader and FORTH write green (ink `$76`, `$55FF00`) on black (paper 0),
as on the PET, in font 0: `putc` puts the byte into the cell as it is, so the screen
shows small letters and the Latin-1 characters. FORTH's cursor swaps a cell's ink and
paper.

ASCII and the PET's letters come from `../display/font.hex` (font8x8_basic, Daniel
Hepper, public domain), the Latin-1 characters from `../display/font8x8_ext_latin.h`
(the same author, public domain); £, the arrows and the graphics characters are drawn
in `make_startfonts.py`, after the PET's sets (what each character is, not its ROM bit
for bit). `../display/preview-startfonts.png` shows fonts 0 .. 3,
`../display/preview-lcarsfont.png` font 4. Font 4, LCARS, is drawn in
`../display/tools/lcars_font.py` (`make_startfonts.py` takes it from there); the GUI
LCARS (`../gui/lcars`) writes its bars and its panes with it.

**The old fonts** (`../display/fonts.hex`: normal, bold, italic, underlined, from
`font.hex` with `make_fonts.py`) are no longer in the bitstream; the video unit's own
test bench still uses them. They go onto the SD card, for FORTH to load into the font
RAM:

    make fonts-sd       build/fonts.bin: the four fonts, raw, 8 KB (16 blocks)
                        (and build/startfonts.bin: the fonts the computer
                        starts with)

On the card they are in FORTH's range `FONTS` (FORTH's block 256 on, the card's
block 2048 on): font n of `fonts.bin` in the card's blocks 2048 + 4n .. + 4n + 3.
FORTH writes them: type `256 RECEIVE` at FORTH's terminal while `make fonts PORT=COM4`
(in `../forth`) runs, which sends `build/fonts.bin` when FORTH asks for it.

A font is 2,048 bytes as the font RAM holds them: 8 a character, the top row first,
bit 7 the pixel on the left (`../display/tools/font_bin.py`).

## The keyboard and the mouse

A USB keyboard and a USB mouse plug into a CH9350L module (a generic one; the book's
chapter 21 uses Kamami's KAmod), wired both ways: the module's TX to pin 42 (`kbd_rx`),
through a 2.2k / 3.3k divider, its RX to pin 41 (`kbd_tx`). The wiring and the module's
switches: `../keyboard/README.md`. `../keyboard/keyboard.v`
cuts the module's frames by their length, keeps the keyboard's reports in a queue of 8
(repeats dropped), adds up the mouse's movements, and sends the module the keyboard's
LEDs (LEDS, with CTRL bit 2 TXEN) in the frame an upper CH9350L sends, about once a
second and at each write. All the registers are described in `keyboard.v`;
`../keyboard/README.md` has the wiring.

## Not yet

- a garbage collector in the kernel (a CONS on a full heap throws -257; the Scheme
  app has its own: `../forth/lisp.md`), a monitor
- the loader reads the raw card; files are FORTH's (`../forth/README.md`, Files)
- the flash is only read: writing it (erase, page program) is up to a program
- the flash's pins on the board: tried in simulation only. If the loader always says
  `flash: no image` with an image at `$400000`, check `--mspi_as_gpio` and the pins
- the SDRAM pins in `top.cst` are taken from another open-source project that uses
  the same chip (see the file); if the SDRAM does not answer on the board, they are
  the first thing to check
