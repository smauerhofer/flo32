# The SDRAM at 126 MHz: a test

The flo32 computer runs its SDRAM at the processor's 42 MHz. The chip is rated for 166 MHz. This folder answers, on the board, whether `../cache/sdram.v` can run it at 126 MHz (the HDMI serializers' `fast_clk`, which is there already), and with which clock phase. It is a bitstream of its own; nothing in the flo32 computer uses it.

Not simulated: the model of the SDRAM cannot tell a good phase from a bad one (see `../cache/sdram.v`, clocking). It has been synthesized, placed, routed and packed. The results on the board are below.

| File | What |
|---|---|
| `top.v` | the parts together, with `../cache/sdram.v` (CAS 3, `EXT_CLK` 1, `IOREG` 1) |
| `pll.v` | the fast clock and the SDRAM's clock, its phase set while running |
| `control.v` | the 16 phases, the best one, then run after run with it |
| `tester.v` | 8 MB of random words written and read back, the wrong ones counted |
| `report.v` | the texts on the serial port |
| `top.cst` | the pins, from `../computer/top.cst` |

## Results on the board

**2026-12-19, `IOREG` 0, `RD_NEG` 0** (the controller as flo32 has it): only one phase of 16 works, B, with `RD_LAT` 4. At it, 29 passes (464 runs over the 8 MB) without a wrong word. So the SDRAM itself runs at 126 MHz, but a window of one phase is far too narrow to use.

The counts are not noise, they have a pattern (the causes are conclusions from it, not measured):

- Phases 8, 9 and A: one word in four is wrong (0007E000 = 63 words of each kilobyte). That fits the first word of each written line: the data pins were switched to output too late. One inverter switched all 32 of them, from up to 80 tiles away.
- Phases C and D: exactly 7 of 16 kilobytes are wrong (000DF200). That fits address lines that arrive at the wrong edge: their registers were 1 to 56 tiles from the pins.

This bitstream also missed its timing (119 MHz), but in `report.v` only, which prints; that is corrected.

The same bitstream, left running, made its first errors after some minutes (pass 008C, about 2,200 runs): data bit 30 only, the pin with the longest wires of all. So even phase B was on the edge.

**2026-12-20, `IOREG` 1 by nextpnr's `--vopt ioreg_in_iob`, `oreg_in_iob`:** no phase worked, and the serial text was garbled. Neither says anything about the SDRAM: gowin_pack does not write such registers into the bitstream (Apicula issue 668, https://github.com/YosysHQ/apicula/issues/668), so inputs read 0 and outputs, the serial line too, came without their register.

**2026-12-20, `IOREG` 1 by the primitives `ODDR` and `IDDR`:** all pins switch in their own I/O cell, wherever the placer puts the rest. Checked in the bitstream: the 54 ODDR are there, and the IDDR change it too.

- First run: `no phase works`, but the phases seen (4 .. F) gave the very same counts, with `RD_LAT` 9 half right. The counts are exactly those of a memory that holds words 0, 1, 1, 1 of every four: the pins stopped driving 2 ticks too early in a write, as the direction (TX) passes the ODDR 2 ticks faster than the data, and the wires kept word 1. Reading was right, with at least 12 phases alike.
- `../cache/sdram.v` now delays the direction by 2 ticks (and drives a tick longer on both sides).
- Second run: **it works.** With `RD_LAT` 9, 13 of 16 phases are without an error: 4 .. F and 0; only 1, 2 and 3 fail. Best phase A, 6 steps (3 ns) from either end. The same with `SEED=2`, phase for phase, so the placement no longer matters. With phase A: 592 runs over the 8 MB (seed 1, pass 0025) and 112 (seed 2) without a wrong word. Then half an hour without a break: pass 05CC, 23,744 runs (about 50 billion words read), not one wrong.

**For flo32:** `IOREG` 1, `EXT_CLK` 1, CAS 3, `RD_LAT` 9, `RD_NEG` 0, and `PSDA_SEL` `"1010"` (phase A) on the 126 MHz rPLL's `CLKOUTP`.

`RD_LAT` 9 has its price: a cache line takes about 16 ticks of 126 MHz (127 ns), so with the bridge about 7 ticks of the processor, against 8 now. What 126 MHz gains is bandwidth: the video unit's and the blitter's bursts.

## What flo32 would gain (measured 2026-12-20, at 42 MHz)

The processor's counters (`PERF`) for a loop that misses the cache at every turn, `: MISSES 20 0 DO 262144 0 DO I @ DROP 16 +LOOP LOOP ;`:

| screen | TICKS | MEMWAIT |
|---|---|---|
| text | 10,662,703 | 47.3 % |
| graphics (every block) | 11,836,811 (+ 11.0 %) | 52.4 % |

So graphics video costs the processor 3.6 ticks a miss, 11 % in this worst case. The SDRAM at 126 MHz would win back most of that (estimate: the loop about 12 % faster under graphics, 3 % under text); an ordinary program misses far less often and gains far less.

## How to run it

```
mv Makefile.txt Makefile
make board
make flash
make term PORT=COM4        # 115,200 baud; the test starts 4 s after make flash; S1 starts it over
```

The first lines in the terminal may be old: the USB chip keeps about 8 KB of what was sent while no terminal was open, also from the bitstream before. What counts begins with the title line after S1.

`make flash` writes only the FPGA's SRAM: switch the board off and on and flo32 is back. The test overwrites all of the SDRAM.

## What it says

An example of the form (made up, not measured):

```
flo32 SDRAM test: 126 MHz, CAS 3, IOREG 1, RD_NEG 0
RD_LAT         4        5        6        7        8        9        A        B
phase 0 001F4000 001F6000 001FBFE0       ok 001FDFE8 001FFFF0 00200000 001FE000
...
best: phase 8, RD_LAT 7, width 09 of 16
pass 0001: phase 8, RD_LAT 7, wrong words       ok, bits 00000000
```

- **phase**: how much later than the controller's clock the SDRAM's clock comes, in 16ths of a period (0.5 ns at 126 MHz), in hex.
- **The eight columns** (`RD_LAT` 4 .. B, in hex): how many of the 2,097,152 words (200000 hex) a controller with this `RD_LAT` would have read wrong; `ok` is none. One build shows all eight (`tester.v` says how). At most one column of a line can be `ok`.
- **width**: how many neighbouring phases work (15 and 0 are neighbours). The best phase is their middle.
- **pass**: 16 more runs over the 8 MB with the best phase, a few seconds. Wrong words add up from the first run on. A 1 in **bits** is a data line that was wrong at least once.

`no phase works`: try a slower clock, and `IOREG=0` to see whether the board still does what it did.

If all 16 lines are the same, the phase did not change: the tools did not take the PLL's dynamic phase.

## What to try

| | |
|---|---|
| `make flash SEED=2`, `SEED=3` | the same design placed differently: with the registers in the I/O cells the phases should hardly move |
| `make flash IOREG=0` | the registers anywhere, as in the first test |
| `make flash RD_NEG=1` | the data taken at the falling edge: reading moves against writing by half a period |
| `make flash MHZ=108`, `MHZ=84` | a slower clock, if 126 MHz is too narrow |

**Good enough for flo32:** a width of 5 or more, the middle staying within a phase or two over the seeds, and no wrong word in half an hour of passes, the board warm.

## Timing

nextpnr routed it at 136 and 137 MHz on the PC (two seeds), for 126 MHz. `make board` prints two lines: the first is nextpnr's guess after placing, and may say FAIL; only the second, after routing, counts. If that one fails, make stops: try another seed. `IOLOGICI: 32` and `IOLOGICO: 54` say that the registers are in the I/O cells.

## Using the result

Phase, `RD_LAT`, and `IOREG` go into flo32 like this: the rPLL of `../computer/pll.v` has its `CLKOUTP` free, and `PSDA_SEL` takes the phase as 4 binary digits (phase 8: `"1000"`). The controller then needs a bridge between the processor's 42 MHz and its 126 MHz for the cache, the video unit and the blitter, and the line buffer a write port at 126 MHz. None of that is written yet.
