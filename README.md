# flo32

A 32-bit computer of my own, in Verilog, for one small FPGA board: the Sipeed Tang Nano 20K.

The processor is new: a pipelined 32-bit CPU with 1 to 4 byte opcodes, 32 registers and a stack machine's T, S and R, made for FORTH, C and LISP; a small stack cache answers most pops without a wait. Around it: the board's 8 MB SDRAM behind an 8 KB 2-way cache, an HDMI picture of 640 x 480, a USB keyboard and mouse, sound (the speaker, the HDMI cable or both), a serial port, the microSD card and the SPI flash. After the boot loader, the computer is a FORTH machine that takes its words from the keyboard or the serial port alike.

It grew out of the book and video series *Our Own 6502, Gate by Gate* by Yves Robert, and reuses some of its code (below).

## Where it stands

On the board, the computer boots over the serial port and runs FORTH:

```
flo32 boot
flash: no image
sd card: no card
serial port: send the image
loading 000034CC bytes to 00000000 ok, start at 00000000
flo32 FORTH, 2080656 bytes free
> : SQ DUP * ;  ok
> 7 SQ . 49  ok
>
```

LISP has its own support in the processor: tagged values, CAR / CDR / CONS as opcodes, a heap limit that traps to the garbage collector, and a Lisp stack (LSP, LPUSH, LPOP) for the values the collector must find. A Scheme runs on it, written in FORTH, with a compiler to flo32 code: `5000 LOAD` on the board (`forth/lisp.md`).

```
scheme> '(1 "two" #\3 #(4 5))
'(1 "two" #\3 #(4 5))
scheme> (map (lambda (n) (bit-count n)) '(7 255 1023))
(3 8 10)
```

## What is where

| Folder | What |
|---|---|
| `cpu` | The processor: one folder per pipeline stage (`stage1` fetch ... `stage5`), the interrupt controller, the instruction set (`isa.md`) and its design (`cpu.md`) |
| `cache` | The cache (8 KB, 2-way set-associative) and the SDRAM controller, with a model of the SDRAM |
| `sdramtest` | A test on its own: does the SDRAM run at 126 MHz, and with which clock phase? (`sdramtest/README.md`) |
| `decode` | The instruction decoder |
| `display` | The video unit: 80 x 60 cells, each 8 x 8 block text or 8-bit graphics, a 256-colour palette (`$VH`: brightness, hue; the last 64 LCARS's) with an alpha to mix the graphics with the text, eight fonts (three free; font 4 the LCARS font), lines read from the SDRAM in bursts; 32 sprites; the blitter (fills and copies rectangles in the SDRAM by itself) |
| `keyboard` | USB keyboard and mouse through a CH9350 module, both ways (the LEDs go back to the keyboard) |
| `audio` | Stereo sound through the board's I2S amplifier (mixed to mono) and/or the HDMI cable (`computer/hdmi.v`): two banks of 512 stereo samples, an interrupt when one is played |
| `uart` | The serial port |
| `sdcard` | The microSD card, with a model of the card |
| `timer` | Two timers, one for slow and one for fast events |
| `rtc` | The real-time clock: an I2C master for a DS3231 module (and its EEPROM), the DS3231's 1 Hz; a PCA9685 PWM module (16 servo / LED outputs) on the same bus (`forth/source/pwm.fb`) |
| `extint` | Four interrupt inputs on the pins of LED0 .. LED3 (edge or level, debounce), lines 7, 9, 11, 13 |
| `leds` | The board's LEDs, a first test on its own (the computer no longer uses them: their pins are inputs) |
| `computer` | The whole computer: the top of the design, the address map, the boot loader (`boot.s`) |
| `forth` | The FORTH kernel: subroutine threaded with inlining, tasks, 4 KB blocks on the SD card, an assembler (`CODE ... END-CODE`, `forth/assembler.md`); apps on the card, among them a Scheme (`forth/lisp.md`) |
| `toolchain` | Assembler, librarian, linker, boot image maker and SD card reader in C# (.NET 10, Visual Studio 2026) |
| `docs` | How to put the bitstream and the kernel onto the board (flash, SD card) and take them off again (`docs/boot-images.md`); background notes, not used by the build: OKAD, Chuck Moore's chip design tools, and the F18A core (`docs/okad-notes.md`) |

Each folder has its own test benches and Makefile; the bigger ones have their own README.

## What you need

- A Sipeed Tang Nano 20K and a USB-C cable, an HDMI monitor, a microSD card.
- For the keyboard and mouse: a CH9350 module and a 2.2k / 3.3k divider on its TX (`keyboard/README.md`).
- Optional: a DS3231 module (the clock), a PCA9685 module and a 5 V supply for servos (`computer/README.md`).
- The OSS CAD Suite (Yosys, nextpnr, `gowin_pack`, openFPGALoader, Icarus Verilog): https://github.com/YosysHQ/oss-cad-suite-build/releases/latest
- The .NET 10 SDK for the toolchain, `make` and Python 3.

## How to use it

On Windows, in the MinGW64 shell. Some folders hold `Makefile.txt`: rename it to `Makefile` first.

```
source ~/oss-cad-suite/environment       # once in each terminal
cd toolchain && make publish && cd ..    # flo32as, flo32ar, flo32ld, flo32img, flo32card into toolchain/bin
cd computer && make test                 # the whole computer in simulation
make flash                               # the bitstream into the board
cd ../forth && make boot-serial PORT=COM4   # boot FORTH over the serial port and talk to it
```

A new board and an empty SD card, everything onto them in one go (the bitstream into
the flash; the kernel, the fonts, every app and the LCARS GUI onto the card):

```
cd forth && make card PORT=COM4
```

To make them stay (the flash, the SD card) and to undo that: `docs/boot-images.md`.

## How it is written

I write this code with the help of Claude, the AI model made by Anthropic. What goes on the board has run on my own Tang Nano 20K.

## License

MIT: the text is in the `LICENSE` file.

Code from other people keeps its own terms:

- `computer/raster.v`, `computer/tmds.v`, `computer/serializer.v` and font 3 are copies from *Our Own 6502, Gate by Gate* (https://yvesrobert.com/6502), MIT, copyright (c) 2026 Yves Robert. Other parts start from the book's code too.
- `display/font8x8_ext_latin.h` (font 0, Latin-1) is public domain, by Daniel Hepper after Marcel Sondaar and the IBM VGA fonts.
- Fonts 1 and 2 recreate the PETSCII character sets of the Commodore PET. They are not covered by the MIT license; their rights, if any remain, belong to their owners.
- Font 4 is drawn here (`display/tools/lcars_font.py`) after the look of the LCARS screens of *Star Trek*; it copies no font file. LCARS and Star Trek are trademarks of their owners.
