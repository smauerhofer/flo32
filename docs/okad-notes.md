# OKAD notes

Notes on OKAD, Chuck Moore's VLSI design tools, and on the F18A core that came out of them. They are background reading for flo32: nothing here is used by the build.

## What OKAD is

- Moore's own CAD system for chips, started in 1990 because the commercial tools did not let him do what he wanted.
- The first versions ran on OK, a tiny Forth-like OS he entered by hand with a debugger. In 2001 he rewrote the tools in colorForth (OKAD II); colorForth itself grew out of OKAD's scripting language.
- About 500 lines of colorForth cover layout, design-rule check, extraction, simulation and GDS II output.
- Chips made with it: MuP21 (1990s), F21, i21, the c18 core (2001), SEAforth, and the GreenArrays GA4 / GA144.
- It was never released as a product. What is known comes from Moore's website, talks, and Jeff Fox's UltraTechnology pages.

## 1. Layout: a grid of tiles

- The chip is a 2D array of square **tiles**. The tile size is the smallest one that meets the fab's design rules (around 0.58 µm in Moore's list of typical rules).
- **One tile = one 32-bit word.** Example i21: 3.3 x 4.1 mm die, 1250 x 1562 tiles of 2.6 µm, about 7.8 MB.
- Six layers per tile:

| Layer | Bits | Colour |
|---|---|---|
| N-well | 1 | yellow |
| Diffusion (n+ or p+, set by the well bit) | 3 | green |
| Poly | 3 | red |
| Metal-1 (no contact bit) | 2 | blue |
| Metal-2 | 3 | silver |
| Metal-3 | 3 | cyan |

  The rest of the word holds housekeeping bits (net owner, highlight bits).
- Encoding of a layer (poly, metal-2, metal-3): bit 0 = trace from this tile's centre to the right neighbour's centre, bit 1 = trace up to the neighbour above, bit 2 = contact. Connectivity is therefore implicit in the bits.
- A contact on diffusion, poly or metal-2 implies a metal-1 contact; a metal-3 contact implies a metal-2 contact.
- Diffusion values: 0 none, 1 diffusion, 3 diffusion contact, 5 substrate contact, 7 contact ignored by net extraction (prevents loops when tracing paths).
- Hierarchy: tiles → gates → modules → chip. A gate is a Forth word that takes one parameter, its position, and writes its tiles.
- Routing is manual: choose a layer, then a distance left / right / up / down. Moore prefers this because at sub-micron sizes the wiring capacitance matters and he wants to see it.
- Gate sizing rules of thumb: in an inverter the p-transistor is twice as wide as the n-transistor; in a NAND the n-transistors are doubled because two in series carry half the current.

## 2. Compile, check, extract, output

- Running the description builds a flat layout of a module or of the whole chip, shown in 2D or 3D.
- Then: design-rule check, extraction of transistors and nets.
- Compiling in a special context writes GDS II for the fab; Forth code and GDS content map one to one.
- The edit / compile / display loop is fast enough to be interactive.

## 3. Simulator

- Integer difference equations, no SPICE (Moore found it too complex and not accurate enough).
- Units: charge aC, current µA, time ps, voltage mV, capacitance fF, temperature µK. Core relations: dQ = I·dt, V = Q/C.
- Time step 7.8 ps: 4 cycles of 32 steps = 1 ns. A larger step makes small nets unstable.
- Transistor model: `Ids = (D(Vd) - D(Vs)) * G(Vg)`, with D and G as lookup tables of 300 entries, 0–6 V in 20 mV steps. Body at 0 V (n) or 5 V (p). The model is empirical, fitted to one process.
- Temperature correction of the current; the chip temperature rises quickly (ps) and falls slowly (ns).
- Capacitance per tile to substrate: diffusion 3 fF, gate 5 fF, poly 0.4 fF, metal 0.3 fF, metal-2 0.5 fF. Coupling between traces is neglected; gate-drain coupling is modelled.
- Each step: for every transistor compute its current, add the charge to the drain and take it from the source; update the temperature; compute every net's voltage from charge and capacitance.
- Scale: i21 has about 16,000 transistors and 5,000 nets.
- Display: waveforms (up to 30+ traces) over the layout, key transistors shown red / green for on / off, and a simulated memory that can be loaded with code.

## F18A, the core made with it

- 18-bit, unclocked (asynchronous), dual-stack Forth machine.
- 128 words of memory per core (64 RAM + 64 ROM, up to 512 instructions) plus 20 words of stacks and registers.
- Up to 4 instructions per 18-bit word in slots of 5 / 5 / 5 / 3 bits; 32 opcodes; the last slot only holds opcodes whose low two bits are zero.
- Two circular 8-deep stacks under T / S and R; address registers A and B.
- Communication ports to the neighbours are addresses; reading or writing blocks until the other side answers; code can be executed straight from a port.
- GA144: 144 F18A cores in an 8 x 18 mesh.
- Reference: GreenArrays DB001, *F18A Technology Reference*.

## What flo32 can take from it

- Not the layout: an FPGA has no transistors to place.
- The method: describe hardware as Forth words that build structure, keep the edit / compile / view loop short, simulate with plain integer arithmetic.
- The ISA idea: several short opcodes packed in one word, with a shorter last slot, keeps code small.

## Sources

- Chuck Moore, *VLSI Design Tools*: https://colorforth.github.io/vlsi.html
- Layout: https://colorforth.github.io/layout.html
- Simulation: https://colorforth.github.io/simulation.html
- Gates: https://colorforth.github.io/gates.htm
- GDS II: https://colorforth.github.io/rendition.html
- Jeff Fox, *OKAD*: https://ultratechnology.com/okad.htm and *OKAD II*: https://www.ultratechnology.com/okad2.htm
- GreenArrays, *F18A Technology Reference* (DB001): https://www.greenarraychips.com/
