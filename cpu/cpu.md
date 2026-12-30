# flo32 CPU

A 32-bit pipelined processor for the Tang Nano 20K, in front of the cache in
`flo32/cache` (8 MB SDRAM; 8 KB, 2-way set-associative, 16-byte lines).

## Address map

| addresses                 | what                                   |
|---------------------------|----------------------------------------|
| 0x0000_0000 - 0x007F_FFFF | SDRAM, 8 MB, through the cache          |
| 0xF000_0000 - 0xF000_0FFF | block RAM, 4 KB (`stage4/bram.v`)       |
| 0xFFFF_0000 - 0xFFFF_FFFF | I/O, 64 KB                              |
| anything else             | nothing: reads 0, writes ignored        |

The block RAM's base and size are parameters of `stage4/membus.v`.

## Registers

- 32 general registers, 32 bits each (r0 .. r31). r0 is a normal register.
- 4 special 32-bit registers: T, S, R and L, reached only by special opcodes.
  In an instruction (MOVR), the special registers are numbered: T, S, R, L 00000 ..
  00011 (register file); FP 00110, PC 00111, TMPL, TMPH 01000, 01001, ST 01010,
  HLIM 01011, VEC 01100, LSP, LSPL, LSPH 01101 .. 01111, PSP 10000, RSP 10010,
  PSPL .. RSPH 10100 .. 10111, the i-names 11000 .. 11111 (stage 3 and fetch; see
  MOVR in `isa.md`). All 5 bits count: two selectors name the same register
  exactly when they are equal. A special selector with bits 4..2 not 000 is not a
  register of the register file (it never writes one, and reads as 0): stage 3
  reads or writes the register itself, and decode sends no value for it
  (`d_*_use` = 0, so no forwarding).
  T is the top of the parameter stack and S the second (see DUP in `isa.md`); the
  rest of the parameter stack is in memory at PSP. R is the top of the return stack.
  **L is the allocation pointer of LISP**: the tagged address of the next free cons
  cell, which CONS gives out and steps by 8 (see LISP in `isa.md`).
- 4 stack and frame registers of 32 bits, in stage 3 (execute, `stage3/stackregs.v`).
  Instructions read them from the module's own outputs (`d_s3` = 4 .. 6, 13), not through
  its `sel`, so one of them can be read while another is written (`MOV2 FP, PSP`):
  - **PSP**, the parameter stack pointer (selector 0x30)
  - **RSP**, the return stack pointer (0x32)
  - **FP**, the frame pointer (0x26)
  - **LSP**, the Lisp stack pointer (0x2D): LPUSH, LPOP (see LISP, The Lisp stack,
    in `isa.md`); once, not swapped with I

  PSP and RSP are there twice: the program's and the interrupts' (**iPSP** 0x38,
  **iRSP** 0x3A), as are their limits (below). The I flag says which bank is in use;
  the names swap with it (`d_ralt`, `d_walt`: an i-name is the other bank). See
  isa.md, The interrupt stacks.

  Only special opcodes reach them. Reset does not change them (0 after loading the
  FPGA). The stacks grow down one word (4 bytes) at a time and point to the next
  free word: push stores, then decrements; pop increments, then loads. Loads and
  stores can use any of them as a base with a signed offset.
- The flags C (carry), Z (zero), N (negative), V (overflow), in stage 3 next to the
  ALU (`stage3/flags.v`).
- **ST**, the status register (selector 0x2A), in stage 3: the four flags in its low
  bits, bit 0 C, bit 1 Z, bit 2 N, bit 3 V; bit 4 E, the interrupts enabled, and bit
  5 I, in an interrupt (both read only); bits 31..6 read as 0. A write to ST sets
  all four flags from bits 3..0 (the bits above are dropped, E and I stay) and wins over the flags the
  same instruction's ALU op sets: `ADDR ST, T` makes ST = ST + T. It is read
  through `d_s3` = 3 and written with `d_st_we` (`stage3/execute.v`). Like the other
  registers of stage 3 it comes into the ALU on input b only. *(Bits 31..6 free for
  more status bits.)*
- **HLIM**, the heap limit (selector 0x2B), 32 bits, in stage 3 (`stage3/execute.v`):
  the largest L at which CONS allocates; when L > HLIM, CONS raises exception 4.
  Reset clears it (so CONS traps until a heap is set up). Like the other registers of
  stage 3 it comes into the ALU on input b only (`d_s3` = 7).
- **VEC**, the vector table (selector 0x2C), in stage 3 (`stage3/execute.v`): INTR n
  and EXC n jump to VEC + 4n. Bits 9..0 are always 0 (1 KB aligned), so the entry's
  address is {VEC[31:10], 4n}, no adder. Reset sets it to `VEC_RESET` (= `RESET_PC`,
  0xF000_0000). Read through `d_s3` = 8, written with `d_vec_we`.
- **E**, the interrupts enabled, in stage 3: devices may interrupt while it is 1.
  Reset and CLRE clear it, SETE and RTI set it, POPF sets it to bit 4 of R, a device's
  INTR taken clears it (`d_ie`, `d_hw`). ST shows it in bit 4; PUSHF saves ST with it.
- **I**, in an interrupt, in stage 3: a device's INTR taken sets it, RTI sets it to
  bit 31 of the return address (`d_rti`); the INTR puts the old I there. While it is
  1 the interrupts' bank of PSP, RSP and their limits is in use. ST shows it in bit 5.
  See isa.md, Interrupts and exceptions, The interrupt stacks.
- **PSPL, PSPH, RSPL, RSPH**, the limits of the stacks (selectors 0x34 .. 0x37; the
  interrupts' iPSPL .. iRSPH 0x3C .. 0x3F), 32
  bits each, in stage 3 (`stage3/execute.v`): the lowest and highest values PSP and
  RSP may take; bit 0 of each turns its check on. A push, pop, ENTER or LEAVE that
  would take its pointer past an enabled limit does nothing and raises exception 8
  (PSP overflow), 9 (PSP underflow), 10 (RSP overflow) or 11 (RSP underflow). Reset
  clears them (no checks). Read through `d_s3` = 9 .. 12, written with `d_lim_we`.
- **LSPL, LSPH**, the limits of the Lisp stack (selectors 0x2E, 0x2F), 32 bits each,
  in stage 3 (`stage3/execute.v`), as PSPL, PSPH but once: an LPUSH below LSPL raises
  exception 12, an LPOP above LSPH 13. Reset clears them. Read through `d_s3` = 14,
  15, written with `d_lim_we` bits 4, 5.
  See isa.md, The stack limits.
- TMPL and TMPH, 32 bits each (temp lo / temp hi), in stage 3 next to the ALU
  (`stage3/tmplh.v`): TMPL is the quotient of DIVS and the multiplier of MULS, and
  {TMPH, TMPL} can hold a 64-bit value (the ALU's 64-bit shifts are gone since 2026-12-15).
  Read and written by special opcodes.
- TMP, 32 bits, an internal scratch register in stage 3 (`stage3/scratch.v`). No
  instruction can name it; it carries a value from the first step of ROT or DROT to
  the second, and needs no saving (see the sequencer).
- PC, 32 bits, byte address of the next instruction to fetch. It lives in stage 1
  (`stage1/pc.v`).

## Instructions

- 1 to 4 bytes long, little-endian: the first byte is the one at the PC.
- The length is in the top 2 bits of the first byte:

  | first byte bits 7..6 | length  |
  |----------------------|---------|
  | 00                   | 1 byte  |
  | 01                   | 2 bytes |
  | 10                   | 3 bytes |
  | 11                   | 4 bytes |

- The opcodes are in `isa.md`. 0x00 is NOP.
- **Line boundary rule:** the fetch stage only sees one 16-byte line at a time.
  Bytes an instruction would take from past the end of its line are read as 0. The
  next instruction then starts at the 16-byte boundary, the start of the next line: the
  missing bytes are nowhere in memory (since 2026-12-23; before, the next instruction
  started at PC + length, so they had to be there as 0s). So an instruction whose last
  bytes are 0 may be cut off at the end of a line; for any other one that does not fit the
  assembler pads to the start of the next line: a SKIP (0x3C, the PC goes
  to the next line's start in 1 tick), the rest 0 (before 2026-12-16: NOPs, a tick a byte).

## Pipeline

`cpu.v` wires the five stages together: the processor, with a port for lines of code
(fetch) and one for data (memory access), both to the memory system
(`stage4/memsys.v`). `../computer` puts it on the board.

| stage | name   | folder   | status |
|-------|--------|----------|--------|
| 1     | fetch            | `stage1` | done, tested |
| 2     | decode           | `stage2` | done, tested (`decode.v`: register file, sequencer, decoder) |
| 3     | execute          | `stage3` | done, tested (`execute.v` and its parts) |
| 4     | memory access    | `stage4` | done, tested |
| 5     | writeback        | `stage5` | done, tested |

- **Fetch:** reads lines into the instruction buffer (and the next line into the
  prefetch buffer), keeps the PC, hands decode one
  instruction per tick (or an INTR / EXC it makes itself: an interrupt, an exception).
- **Decode:** splits the instruction into its fields and reads the registers. Most
  instructions are one pass through the pipeline; ROT and DROT are issued as two
  steps, CONS as four, by the sequencer (`stage2/sequencer.v`); since 2026-12-12 also
  ABS and MIN .. MAXU as two (a compare, then a select in execute: `RES_SEL`,
  `RES_ABS`, as flo64; isa.md). It holds the register file and T, S, R, L
  (`stage2/regfile.v`; r0 .. r31 in block RAM since 2026-12-12, as flo64: two copies,
  one for each read port, the 2 block RAMs the chip had left):
  - A register is selected with 6 bits: bit 5 = 0 for r0 .. r31 (bits 4..0), 1 for
    a special register (bits 4..0, all 5 counting: 00000 T, 00001 S, 00010 R,
    00011 L here; the others, in stage 3, are not in the register file: never
    written, read as 0). MOVR names them in byte 1; the other special opcodes
    reach them through the selector decode builds.
  - Two read ports (A, B) without a clock, and two write ports for writeback: W
    for any register, W2 for a special register only (`w2_sel`: 00 = T, 01 = S,
    10 = R, 11 = L), for instructions that write two registers, such as DROP. If
    both write the same register, W wins. A register written in the same tick reads
    as the new value.
  - r0 is a normal register. r0 .. r31 are not cleared by reset (0 after loading the
    FPGA); T, S, R, L are cleared by reset, and are also always on outputs t, s, r, l.
- **Execute:** the ALU; works out branch conditions and targets, and memory addresses.
  It holds PSP, RSP and FP, so the stack instructions can work out their memory
  address and step the stack pointer in the same stage, the ALU and its flags
  (`stage3/alu.v`, `stage3/flags.v`), TMPL and TMPH (`stage3/tmplh.v`), the scratch
  register TMP (`stage3/scratch.v`), the forwarding (`stage3/forward.v`) and the stack
  cache (`stage3/stackcache.v`).
- **Memory access:** loads and stores to the SDRAM (through the cache), the mapped
  block RAM and the I/O range. Stage 3 supplies the address and, for a store, the
  data; the data a load reads goes to stage 5 for writeback. Stage 4 has priority
  over stage 1 on the memory bus.
- **Writeback:** writes results back into the register file in stage 2: r0 .. r31
  or a special register T, S, R, L, and a second special register on port W2.

### Stage 1: fetch (`stage1/fetch.v`, `stage1/pc.v`)

- After reset the PC is 0xF000_0000 (`RESET_PC` of `fetch.v`): the processor boots
  from the mapped block RAM, loaded with the FPGA (`BRAM_INIT` of `membus.v`).
- The PC register: at each edge it is reset, loaded (redirect) or stepped by the
  length of the instruction just fetched; load wins over step. `pc` is an output of
  the fetch stage.
- The PC is increased for the next instruction unless an interrupt or exception is
  being injected.
- **Interrupts:** when `irq_pending` is 1 (cpu.v: the device's `irq` and E, through a
  register, not while a device's INTR or CLRE is in execute: `ie_off`), stage 1 hands
  stage 2 `INTR irq_num` (`stage1/irq_sequence.v`) instead of the next instruction,
  with `f_inject` = 1 and `f_pc` = the PC, without changing the PC. Then it fetches
  nothing until a redirect: INTR always jumps (to its vector, or back to `f_pc` when
  execute turns it down). A redirect from an older instruction throws the INTR away;
  if the interrupt is still pending it is injected again at the new PC.
- **Exceptions:** a redirect with `redirect_exc` = 1 (decode, for an undefined opcode:
  to the opcode's own address) makes the next instruction into `f_*` `EXC
  redirect_exc_n` (before any interrupt), with `f_pc` = the failing instruction.
- **16 lines** (2026-12-20): the line store below has 16 lines now (`LB` = 4 in `fetch.v`;
  3: 8 lines, 2: 4 as before). A RAM16SDP4 is 16 deep, so its data and tags take no more
  of them; what grows is the valid bits and their choice. Size: about +100 LUT + ALU (the
  whole computer, YoWASP: 16,108), placed and routed there. Simulated: the GCD test with
  MOD (5 lines, called from a loop) 34,210 -> 30,831 ticks (-10 %); `irq_tb` 387,552 ->
  221,530 ticks (a handler and the code it interrupted both stay). **The store snoop**
  moved with it: a store drops its line from the line store as soon as it is in stage 4
  (`x_*`, `cpu.v`), not when the memory has it. With 16 lines a test found the old code
  run after the store in 2 of 70 random programs: up to some 20 ticks passed. The bus
  serves the store before any line fetch from then on, so the line comes back as written.
  One instruction must lie between the store and the jump to the code it changed.
  On the board (2026-12-20, `cpu_clk` routed 56.43 MHz), ticks 4 -> 16 lines: `30 FIB`
  37,798,049 -> 37,812,026 (the same); the GCD test 15,768,511 -> 14,207,530 (-9.9 %; EMPTY
  3.43 -> 1.71 million); SIEVE 1,165,273 -> 913,459 (-21.6 %; EMPTY 330,241 -> 104,191).
- **The line store** (2026-12-17): fetch keeps 4 lines of 16 bytes, direct mapped (a
  line goes into slot `line[5:4]`), the data and the tags in LUT RAM (RAM16SDP4), the
  valid bits in registers. It hands decode an instruction whenever the PC's line is
  there: after a step into the next line and after a jump alike, with nothing moved
  between buffers. While the PC's line is there and the line port is free, it reads
  the next line into its slot unless it is there (the prefetch, `PREFETCH` = 1; never
  from the I/O range); when the PC's line is not there, it reads that (a demand fill).
  A fill under way is always finished, and its line kept. So a loop of up to 4 lines,
  a call and its return, and a jump into the next line read nothing once their lines
  are in: a taken jump costs only its redirect.
  - Before: one line (the IB) and, from 2026-12-15, the next line (the PB) in
    registers; a redirect emptied the PB, so every jump to another line read it again.
    Measured then (FORTH, the performance counters): a taken jump cost about 7 ticks,
    5 of them reading the line (`DO LOOP`: 14 ticks a round, 7 EMPTY). A first try on
    2026-12-17 with a third register line (a victim buffer) did not place (LUT4 84 %).
  - `stage1/fetch_tb.v` phase 3, a loop of 5 instructions over 2 lines: 23.5 ticks a
    round before, 6.0 now, with no line read; phase 1 (straight code): 0.78
    instructions a tick (0.72 before).
  - Size (yosys 0.33, fetch alone): 638 LUT, 148 DFF, 53 RAM16SDP4 (before: 746 LUT,
    457 DFF). The instruction window is read through the LUT RAM's read port now.
  `next_line` (the PC's + 1 while its line is there, else the PC's) is the bus's guess
  of fetch's next line for the cache's early tag (`cpu.v` `line_next`, `membus.v`
  `f_next_addr`). Fills use the bus while stage 4 does not; an access under way is not
  broken off, so a load that comes during a prefetch waits for it.
- **The store snoop** (2026-12-17; since 2026-12-20 from stage 4 at once, see 16 lines):
  a store (until then: one the data port ended, `data_sel & data_we & data_ready`, a tick late) drops the line it changes
  from the line store, and a fill of that line under way is not used (`line_bad`). So
  code the program writes (the FORTH compiler, `DOES>`, the boot loader) is fetched as
  written however long a slot kept its line. The blitter's writes are not seen: it
  must not write code.
- **UNEXT predicted** (2026-12-16): an UNEXT (0x48, byte 1 bits 7..4 = 0) is taken as a
  jump in fetch: as it goes into `f_*` the PC becomes its target in the same line,
  `{PC[31:4], byte 1 bits 3..0}`, and `f_pred` = 1 goes with it to decode and execute
  (`d_pred`, `e_pred`). For a predicted UNEXT decode puts the next instruction's address
  into `d_imm`, and execute redirects there when the loop ends (R = 0) instead of to the
  target when it goes on. So a loop that goes on costs no tick (before: 2, the redirect
  from execute); its end costs the usual 2. Writes, the pop of R and the stack check are
  as before (they follow R, not the redirect). JUMPS (the counters) now counts an UNEXT
  loop once, at its end. NEXT2, NEXT3 are not predicted (their target needs an adder).
  `PREDICT` = 0 (fetch's parameter) leaves it out. Measured in FORTH (`FOR R@ DROP NEXT`):
  7 ticks a pass before, 2 of them EMPTY. Size: fetch about 86 LUTs more (yosys 0.33).
- **RET in fetch** (2026-12-20): R is the return address, so a RET going into `f_*` takes
  the PC to R at once when no instruction in decode, execute or memory access writes R
  (`r_free`, `cpu.v`; the one in writeback passes through the register file). It is not a
  guess: R then is what the RET finds in execute, so nothing is checked or repaired.
  `f_pred` = 1 goes with it and execute does not jump (`e_jump`); the pop of R and the stack
  check stay. While R is on its way (right after a call, a RET, `>R`) execute jumps as
  before. Not when R's bit 31 is 1: a RET thrown away later may find data in R, and fetch
  must not read the I/O range. `PREDRET` = 0 (`cpu.v`) leaves it out. JUMPS no longer
  counts such a RET. Gain: FIB in simulation 14,143 -> 13,534 ticks (-4.3 %). A RET cost 2
  ticks, but one of them hides behind the pop's memory access, so 1 is won. Size: none to
  speak of (15,976 -> 15,952 LUT + ALU, the whole computer, YoWASP). On the board
  (2026-12-20, `cpu_clk` routed 55.90 MHz): `30 FIB` 39,126,092 -> 37,798,049 ticks (-3.4 %);
  the GCD test (a call of MOD for each step) 15,768,216 -> 15,768,511, nothing, though with
  220,000 jumps fewer: there fetch waits for the lines of code, not for the jump.
- **SKIP** (2026-12-16): a SKIP (0x3C) going into `f_*` loads the PC with the next
  line's start, `{PC[31:4] + 1, 4'h0}`, instead of PC + 1, and counts as stepping out of
  the line (`step_out`): the next line is read where it is (the line store). It goes on to decode
  as a NOP (`decoder.v`: 0x3C defined, no action). Not a redirect: nothing is thrown away.
  Line padding (assemblers, FORTH compiler) costs 1 tick instead of one per byte.
- Gives decode `f_pc`, `f_instr` (4 bytes from the PC, 0 past the end of the line)
  and `f_len`, one instruction per tick while the PC's line is in the line store.
- **The line's end** (2026-12-23): the PC never steps past the start of the next line
  (`pc.v`): when PC[3:0] + length goes over 16, bits 1..0 of the sum are cleared.
  `f_len` stays the length by the opcode; decode's `next` follows the same rule.
  Size (YoWASP): 5 ALU more in each of the two, the LUT RAM and flip-flops unchanged.
  Shown equal to the rule in `isa.md` for every PC and length (yosys `sat`); fetch_tb and
  decode_tb run it (2026-12-27), and fail without it.
- `stall` from decode holds the outputs; `redirect`/`redirect_pc` from a later stage
  moves the PC and throws away the instruction in the outputs.
- Line port: `line_sel`, `line_addr[31:4]` held until `line_ready`; `line_data` is
  128 bits, byte k of the line in bits 8k+7..8k.

Files: `pc.v`, `irq_sequence.v`, `fetch.v`. Tests: `stage1/pc_tb.v` and `stage1/fetch_tb.v`, run with `make test` in `stage1`. With a memory
of 1..8 ticks latency it ran at about 0.46 instructions per tick before the PB,
because every new line cost a fill.

### Stage 2: the decoder (`stage2/decode.v`)

The top of stage 2: the register file, the sequencer, and the decoder that turns
the instruction from fetch (`f_instr`, 1 to 4 bytes) into the two operands and the
control word of execute (see execute.v).

- **Operands:** each comes from a register (`d_*_use` = 1: the register file, read
  with `d_*_sel`, forwarded in execute) or is a value made here (`d_*_use` = 0): a
  LIT's constant (sign-extended), a jump's target, a return address, the PC, the
  shift amount 1, the 0 of NEG.
- **Addresses:** next = PC + length, or the start of the next line when the instruction
  runs over the end of its own (as fetch's PC); one adder makes target = next + the offset of
  CBR, CBRL, JSRS, JSR, JSRL, JMPS, JMP, JMPL, NEXT2, NEXT3; CJMPL's and UNEXT's target is {PC[31:4],
  the offset in the line}.
- **Calls** (JSRS, JSR, JSRL): decode redirects fetch itself as execute takes the
  call (1 tick); execute pushes R and writes the return address into R. When
  execute jumps in the same tick, execute's target wins and the call is thrown
  away. `redirect` / `redirect_pc` to fetch are execute's and decode's together.
- **Jumps** (JMPS 0x43, JMP 0x83, JMPL 0xC3: the calls with opcode bit 0 set, so a
  tail call is the call + 1): decode redirects fetch as for a call (`call` = 1);
  execute has nothing to do (a NOP).
- **MOVR / ADDR / ADCR / SUBR / SBCR:** byte 1 is decoded into the register file
  selector, or one of the stage 3 registers (PSP, RSP, FP, TMPL, TMPH: through
  `stackregs` / `tmplh`), or PC.
- **ADDR .. CMPR (0x50 .. 0x57):** the ALU op from opcode bits 2..0 (ADD, ADC, SUB,
  SBC, AND, OR, XOR, SUB for CMPR). SUBR, SBCR and CMPR with the register first
  (register - T) use the ALU's reverse subtract (RSB, RSC: b - a), as operand B is
  the register. CMPR writes nothing.
- **INCR .. DECWR (0x44):** byte 1 bit 7 = dec, bit 6 = by 4, bits 5..0 any register.
  The register on operand B, the constant on A: `ADD` or `RSB`, all flags.
- **ENTER, ENTER2, ENTER3 (0x46, 0x86, 0xC6), LEAVE (0x30):** one pass each, through
  the `stackregs` ops ENTER and LEAVE, which write RSP and FP in the same tick. ENTER:
  the word at RSP = R (operand A), R = the old FP (`d_s3` = 6), the size on operand B
  (the offset): n words, made 4n bytes in decode (two 0 bits below n). LEAVE: FP = R (operand A, as `w_data`), R = the word loaded
  from FP + 4.
- **LDR / STR (0x84 / 0x85):** byte 1 bits 7..6 the size, bits 5..0 the data register
  (register file only); byte 2 bit 7 signed (LDR), bits 5..0 the address register
  (register file, PC, PSP, RSP, FP). The address goes through `stackregs`' addr
  output: `sel` = none (3) gives 0 + offset, the offset being the register.
- **LDR3 / STR3 (0xC4 / 0xC5):** as LDR / STR, the address = base + offset (byte 2
  bit 6: byte 3 an imm8 or an offset register) through the ALU (`d_addr` = 1). For
  STR3 the constant part of the address can go on ALU input b through a new path
  (`d_b_imm`, `d_imm`), so both operands are free for the register part and the
  data. Not three register file registers in STR3 (two read ports).
- **MOV2 / MOVI2 (0x8C):** byte 1 bit 7 picks MOV2 (byte 2 = the source register) or
  MOVI2 (byte 2 = a signed 8-bit constant); bit 6 must be 0. The value goes through
  the ALU as 0 + operand B with no flags, to any destination. Both registers may be
  in stage 3.
- **ADD2 .. CMP2 (0x90 .. 0x97):** the ops of ADDR .. CMPR (opcode bits 2..0) with
  two register selectors (byte 1 the destination and source 1, byte
  2 source 2). A register of stage 3 goes on operand B (the ALU's b), the other on
  A; at most one may be in stage 3. Opx (byte 1 bits 7..6) must be 00. A subtraction
  is reversed (RSB, RSC) when the destination is that stage 3 register.
- **ADD3 .. CMP3 (0xD0 .. 0xD7):** the same ops with three register selectors (byte 1
  the destination, bytes 2, 3 the sources). The source in stage 3 (at most one) goes
  on operand B, a subtraction is reversed when that is source 1. CMP3 writes the new flags {V, N, Z, C} into the destination (result
  source `d_res` = 6 in execute); its destination cannot be PC.
- **ROT, DROT:** two steps, by the sequencer (`d_step`).
- **The decoder and the pre-decode:** all of the above is in `decoder.v`, a function
  of the instruction, its PC and length, and the step. `decode.v` uses it for the
  control word of the instruction in `f_*`, and twice more for the registers the
  operands read (`d_a_use`, `d_a_sel`, `d_b_use`, `d_b_sel`), worked out a tick early
  and kept in registers: on fetch's next instruction (`f_next_instr`, step 0) and on
  this one at its next step; `f_load` and `advance` pick one at the end. The next
  step's are a small table since 2026-12-12 (only ROT, DROT, CONS, LPUSH, LPOP, ABS
  and MIN .. MAXU have later steps), no longer a third copy of the decoder: decode
  2,751 -> 2,511 LUTs. So the
  register file reads from a register, not from the end of the decoder. Its block RAM
  reads at the edge: decode gives it the selector of the next tick too (`a_nsel`,
  `b_nsel`: what `d_a_sel`, `d_b_sel` will be), and the file passes through a write
  made at the edge of the read (`byp_a`, `byp_b`) and one made in the tick. With
  `FLO32_SIM` decode checks every tick that they are what the decoder makes of the
  instruction in `f_*`.
- **The constants (2026-12-15):** the decoder's case no longer writes the 32-bit
  constants `a_const`, `b_const` and `d_imm` itself, only where each comes from: K,
  one of 8 small constants (0, 1, 3, 4, 8, -1, 8000_0000, 7FFF_FFFF; a code for each
  output), P, a value of the PC (next, target, CJMPL's / UNEXT's local target, the PC),
  or L, a literal of the instruction's bytes (LIT8 .. LIT24, a signed b2 or b3, 4 * the
  unsigned b1, b2:b1, b3:b2:b1, LITH, TTAG, SHI). One P and one L are shared by the
  three outputs: no instruction needs two different P or two different L at once.
  Proved equal to the decoder before (yosys `miter -equiv`, `sat -prove`, every input);
  the decoder 1,534 -> 1,318 LUT + ALU (yosys, alone).
- **LISP (0x2C .. 0x33, 0x47, 0x87):** CAR, CDR load into T from T - 1, T + 3 (the
  address through the ALU, as LDR3); RPLACA, RPLACD store S there (the offset on
  `d_imm`, as STR3). CONS is four steps (`d_step` 0 .. 3): 0 the check, L on A, HLIM
  on b (`d_s3` = 7), ALU `RSB`, with `d_trap` and the CONS's PC in `d_imm` (where
  execute sends fetch back with exception 4 when it traps); 1, 2 the stores
  of S and T at L - 1, L + 3 (and T = L); 3 the pop into S and L = L + 8 on W2. TADD,
  TSUB are ADD, SUB with ALU ops `TADD`, `TSUB`. LSLI .. RORI (0x47): byte 1 bits 7..5
  the ALU's LSL, LSR, ASR, ROL, ROR, the count (4..0) on operand B. TTAG (0x87):
  {mask, value} on operand B, ALU `TTAG`, flags mask Z.
- An opcode that is not defined (byte 0) goes on as a NOP, and decode redirects
  fetch back to it with an exception (`redirect_exc`, `redirect_exc_n` = 1): fetch
  injects EXC 1 there. MOVR / ADDR .. CMPR with a register that does not exist or
  byte 1 bit 7 set still do nothing (a NOP).
- INTR (0x49), EXC (0x4A): 4n on port A (a constant), R on port B (the push's data),
  the return address in `d_imm` (`d_res` = 7): the next instruction for INTR from
  memory, `f_pc` for EXC and for an injected INTR; `d_vec` = 1, `d_hw` = 1 for an
  injected INTR. CLRE, SETE (EXT 0x7F 0x08 / 0x09): `d_ie`; RTI (0x36): RET with `d_ie` = set.
- **EXT (0x7F):** byte 1 the extended op. CLRC .. SETV (0x00 .. 0x07): an ADD of two
  constants whose flags are the value wanted, `d_fmask` = only that flag, nothing
  written. CLRE, SETE (0x08, 0x09): `d_ie`. Any other byte 1: a NOP. 0x34, 0x35 (were
  CLRE, SETE) are now LPUSH, LPOP: two steps each, a push of LSP (`d_sp_sel` = 100)
  and a DROP, a DUP and a pop of LSP.
- WAIT (0x37): a jump (always) to the next instruction with `d_wait`: execute holds
  it until a device asks. PUSHF (0x38): as PUSHS, R = ST (`d_s3` = 3, `d_res` = 3).
  POPF (0x39): as POPS into ST: `d_st_we`, `d_ie` = 11 (E = the result's bit 4).
- RDUP (0x3A): as PUSH without a write of R: R on port A is the data of the push of
  RSP. RDROP (0x3B): as POP without a write of T: the pop of RSP into R.
- SET, SETB (0x4B), SET2, SETB2 (0x8B): the true value (-1, 1) on operand A, the
  register on B (for TZ), `d_cond`, `d_res` = 8 (A if the condition holds, else 0).
- ADDI2, CMPI2 (0x8A): the constant (byte 2) on A, the register on B (or `d_b_s3`),
  ALU `ADD` / `RSB`, as INCR.
- ABS, CLZ, PCNT, RBIT (0x89, byte 1 bits 7..6), LSL2 .. ROR2 (0x98 .. 0x9C), LSL3 .. ROR3
  (0xD8 .. 0xDC), MIN2 .. MAXU2 (0xA0 .. 0xA3), MIN3 .. MAXU3 (0xE0 .. 0xE3): register
  file registers only (`df`, `sf`, ...): the first value on A, the second (the shift
  count) on B, the ALU op (6 bits now: `CLZ` 32 .. `MAXU` 38), the result into the
  destination.
- The stack check: `d_chk` bit 0 with every push and pop (the tasks `push_`, `pop_`)
  and with ENTER (4n on `d_imm`) and LEAVE; not with INTR and EXC, nor the second step
  of ROT / DROT / LPUSH / LPOP. CONS has bit 1 at step 0 (the pop of PSP of its step
  3), and none at step 3; LPUSH bit 1 at step 0 (its DROP's pop of PSP), LPOP bit 2 at
  step 0 (its pop of LSP). `d_pc` = `f_pc`: execute sends a failed check back to it.
- Size: about 1,170 LUTs, 130 flip-flops and 16 RAM16SDP4 (r0 .. r31 with two read
  ports) (`make size` in `stage2`) until 2026-12-12; now r0 .. r31 are in 2 block RAMs
  instead of the RAM16SDP4, which the chip builds of its LUTs. The opcodes of 2026-11 (WAIT, PUSHF, POPF, SET,
  ADDI2, ABS .. PCNT, the register shifts, MIN .. MAXU, the stack check) added about
  280 LUTs and 50 ALU by yosys 0.33.

Test: `stage2/decode_tb.v`: the whole pipeline (fetch, decode, execute, memory
access, writeback) on 64 KB of random machine code (every defined opcode, LPUSH and LPOP
too, random operands, some undefined opcodes, which raise exception 1: a handler skips them;
the code keeps the line rule; now and then an instruction is cut off by the end of its
line), with a code memory
of 1 .. 8 ticks and a data memory of 1 .. 4 ticks (every address a word of its own, as the
stack cache needs). A byte-level reference runs the
same code from PC 0, following every jump, for 60,000 instructions; every register
write, every store and every jump of the pipeline must be the reference's, in
order; a RET taken in fetch counts as a jump, an UNEXT that goes on does not (its end
does). The test fails too when decode's own check of the pre-decode finds an error.
With `-DTRACE` decode_tb also writes every register write, store and jump, tick
by tick, to `decode_trace.txt`: a change that must not change what the processor
does (a decoder clean-up, a timing fix) must give the same file before and after.
The operand rule the decoder follows (by length, and stage 3 only on B) is in
isa.md, "Which byte feeds which ALU input".

### Stage 2: the sequencer (`stage2/sequencer.v`)

- ROT (0x0E), DROT (0x0F), LPUSH (0x34) and LPOP (0x35) are issued as two steps,
  CONS (0x31) as four, each one
  pass through the pipeline; every other instruction as one. `d_step` (0 .. 3) tells
  decode which step it issues, `d_last` whether it is the instruction's last.
- The instruction stays in fetch's `f_*` for all its steps: the sequencer holds fetch
  with `stall` while the steps before the last go out (and whenever stage 3 does not
  take an instruction, `hold`).
- **No interrupt between the steps:** fetch injects an INTR or EXC only when
  decode takes `f_*`, and it holds `f_*` while `stall` is 1. So TMP, which carries a
  value from step 0 to step 1, never has to be saved by an interrupt handler.
- A redirect starts again at step 0. Redirects come from execute, from the
  instruction just before the one in decode, which is never half issued. The one
  exception is on purpose: the trap of CONS comes from its step 0 and throws away its
  steps 1 .. 3.

Test: `stage2/sequencer_tb.v`, with the real fetch stage, random holds, redirects
and interrupts; checks that the steps of ROT, DROT, LPUSH, LPOP, ABS, MIN2 .. MAXU2,
MIN3 .. MAXU3 (two each) and CONS (four) always follow each other
directly, with nothing in between, even with an interrupt pending, and that a CONS
whose step 0 traps leaves the next instruction at step 0.

### Stage 3: execute (`stage3/stackregs.v`)

- PSP, RSP, FP and LSP. One instruction per tick picks one of them with `sel`
  (000 = PSP, 001 = RSP, 010 = FP, 100 = LSP, 011 = none) and an operation with `op`:

  | op  | name | `addr` to memory access | register at the edge |
  |-----|------|-------------------------|----------------------|
  | 000 | BASE | ptr + offset            | unchanged            |
  | 001 | PUSH | ptr                     | ptr - 4              |
  | 010 | POP  | ptr + 4                 | ptr + 4              |
  | 011 | SET  | -                       | `w_data`             |
  | 100 | ADD  | ptr + offset            | ptr + offset         |
  | 101 | ENTER | RSP                    | RSP = RSP - 4 - offset, FP = RSP - 4 (both, whatever `sel` is) |
  | 110 | LEAVE | FP + 4                 | RSP = FP + 4, FP = `w_data` (both) |

- `offset` comes sign-extended from decode. `value` is the selected register now
  (to move it into a register). The register changes only when `en` is 1.
- `psp`, `rsp`, `fp`, `lsp` are always on outputs.
- Three adders (2026-12-15, were six): one shared adder, (LEAVE ? FP : value) +
  (PUSH ? -4 : POP or LEAVE ? 4 : offset), makes every sum but ENTER's; ENTER keeps
  RSP - 4 and RSP - 4 - offset. The adder's inputs are picked by `op` only, never
  by `en`, which still only enables the registers (see Timing). Proved equal to the
  six-adder version (yosys `equiv_induct`); 950 -> 826 LUT + ALU.

Test: `stage3/stackregs_tb.v`, run with `make test` in `stage3`.

### ALU (`stage3/alu.v`) and flags (`stage3/flags.v`)

- No clock. Inputs `a`, `b` (32 bits), `cin` (carry in), `op` (5 bits); outputs `y`,
  `y2` (32 bits) and `flags` = {V, N, Z, C}.
- Ops:
  - ADD, ADC, SUB, SBC;
  - MUL, SMUL: unsigned and signed 32 x 32 -> 64 on the on-chip multiplier
    (`stage3/mul.v`): `y` = low word, `y2` = high word;
  - CSUB: a - b if no borrow, else a;
  - MULS: the step of a 32 x 32 multiply: a + b if cin (else a), on 33 bits, then
    shifted right; `y2[0]` = the bit shifted out (into TMPL[31]);
  - DIVS: the step of a 64 / 32 division: {cin, a} - b if it fits, else {cin, a},
    on 33 bits, then shifted left; C = the bit shifted out, `y2[0]` = the quotient
    bit;
  - AND, OR, XOR, NOT;
  - LSL, LSR, ASR, ROR, ROL: 32-bit, by `b[4:0]`;
  - ROLC, RORC: rotate by one through the carry (33 bits {C, a});
  - ASL: by one, bit 31 kept (2* for signed numbers; V = it overflows);
  - (ops 12 .. 16, LSL64 .. ROR64, the 64-bit shifts by one bit: dropped 2026-12-15,
    to save LUTs; no opcode ever made them. They give the adder's sum now.)
  - TADD, TSUB: ADD and SUB for LISP fixnums, V also set when the low 2 bits of a or
    b are not 00;
  - TTAG: y = (a ^ b[7:0]) & b[15:8] on the low 8 bits, so Z = the tag test.
  The 32-bit ops give `y2` = 0.
- C: the carry out of an add; for a subtract 1 = no borrow (as the 6502); for a
  shift the last bit shifted out. Ops that do not set C (logic, a shift by 0) give
  C = `cin`. Z: the result is 0 (all 64 bits for MUL, SMUL). N: bit 31 of the
  result (bit 63). V: signed overflow of an add / subtract / ASL / LSL (for LSL by
  n: the top n + 1 bits of a are not all equal), bit 30 of the result for AND, OR,
  XOR, NOT, 0 for all other ops.
- The shifts and rotates are a multiply by a power of two (2026-12-15; before, a
  funnel of five stages of muxes, the bits reversed for the left ones): a * 2^k on a
  second MULT36X36 (`shmul` in `mul.v`), k = n for LSL and ROL, 32 - n for LSR, ASR
  and ROR. The low word is a << k, the high word a >> (32 - k): LSL takes the low
  word, LSR and ASR the high one, ROL and ROR both, ORed. ASR (and LSL, for its V)
  multiply signed, so the high word fills with the sign. A shift right by 0 is a
  itself (not multiplied). C: LSL p[32], LSR / ASR p[31], ROR bit 31 of y, ROL bit 0;
  LSL's V: bits 63 .. 31 of the signed product not all equal. Checked against the
  funnel version on 200,000 random inputs of every op (all equal).
- `flags.v`: the flags register. Decode gives each opcode a 4-bit mask of the flags
  it updates; they are written as the instruction leaves execute, so the next
  instruction sees them with no forwarding. Reset clears them. Carry in: chosen by
  decode, normally the C flag (for ADC, SBC, ROLC, RORC, and to keep C for ops that
  do not set it).
- **Two b inputs, two results** (for timing): `b` (operand B, or a register of stage 3,
  or `d_imm`) goes only to the adder and the logic ops; `bo` (operand B itself) to the
  shifter's amount, the multiplier and TTAG, which never take a register of stage 3.
  DIVS and MULS use the adder since 2026-12-15 (they had their own 34- and 33-bit
  adders on `bo`): DIVS as a - b, with q = cin | the carry, MULS as a + (cin ? b : 0).
  For them decode never puts a register of stage 3 or `d_imm` on `b` (proved on
  `decoder.v` with yosys `sat`), so `b` = `bo` and the path from a register of stage 3
  still does not go through them; nor does execute read `ya`, `flags_a`, `flags_s` for
  them (proved the same way), which now carry their sums. `ya` / `flags_a` are y and the flags of
  the adder and logic ops alone: execute writes the registers of stage 3 (PSP, RSP, FP,
  TMPL, TMPH, ST, HLIM), jumps through the ALU and forms ALU addresses from them (its
  short result `rs`), so no path runs from a register of stage 3 through the divider or
  multiplier back into one. Before this, the core routed at 49 .. 52 MHz in
  `timing/core.v` (the same with and without the LISP opcodes), the path being
  `stackregs` sel -> s3 -> ALU b -> the divider -> y -> r -> FP.
- `mul.v`: one MULT36X36 of the GW2AR with all its registers bypassed (the product in
  the same tick); signed or unsigned (`sgn`). In simulation (`-DFLO32_SIM`, set by the
  Makefile) a plain multiply stands in for it. `shmul`, in the same file, is the
  shifter's: the same, but b always zero-extended (b may be 2^31).
- The result `y` (2026-12-15): an AND-OR of a few shared sources instead of a case of
  20 items: the sum; the logic ops in one LUT a bit (op[1:0]: AND, OR, XOR, NOT, also
  for `ya`); the shifter; a (CSUB not taken, HIB's low 24 bits); one source shifted
  left by one (ROLC, ASL, DIVS: a, or for DIVS the kept remainder) and one shifted
  right by one (RORC: {cin, a}, MULS: the sum); the product; HIB's top byte; TTAG.
  Proved equal to the case version for every input (yosys `sat`).
- Size: by yosys 0.33 alone (`make size` in `stage3`, no wide LUTs), 2026-12-15:
  814 LUT4, 79 carry cells and 2 MULT36X36 (one for MUL and SMUL, one for the
  shifts); with the funnel shifter 987 LUT4, 74 carry cells and 1 MULT36X36. (Earlier
  that day, by the newer yosys: about 1,090 LUTs, 50 carry cells; 1,197 and 106 before
  the trims.)

Tests: `stage3/mul_tb.v`: the multiplier, signed and unsigned, against 64-bit
integer arithmetic. `stage3/alu_tb.v`: every op against a reference written another way (64-bit
integer arithmetic, shifts one bit at a time), on edge values with both carries, at
every shift amount and on 200,000 random cases (ops 12 .. 16 skipped: free); 3,000
divisions done with ROLC and
CSUB as a program would; and the flags register with random
masks, `en` and reset.

### Execute, the whole stage (`stage3/execute.v`)

The wiring of stage 3: forwarding, the ALU (with the multiplier), the flags, the
branch conditions, PSP / RSP / FP, TMP, TMPL / TMPH; stage 3's output registers
`x_*` for stage 4; and the redirect for fetch.

With each instruction decode gives the two operands (`d_a_*`, `d_b_*`) and a
**control word**, held in stage 3 with the instruction:

| field | what it says |
|-------|--------------|
| `d_alu_op` | the ALU op (6 bits) |
| `d_cin` | carry in: 0, 1, the C flag, TMPL[0] (MULS) |
| `d_fmask` | the flags it updates {V, N, Z, C} |
| `d_a_tmpl` | ALU input a = TMPL (else operand A) |
| `d_b_s3`, `d_s3` | ALU input b = the stage 3 value (else operand B); s3 (4 bits) = `d_imm`, TMPL, TMPH, ST, PSP, RSP, FP, HLIM, VEC, PSPL, PSPH, RSPL, RSPH, LSP, LSPL or LSPH |
| `d_res` | the result r (4 bits): ALU y, operand A, operand B, s3, TMP, ALU y with TMPL[31] in bit 0 (DIVS), the ALU's flags (CMP3), `d_imm` (a return address: INTR, EXC), or operand A if the condition `d_cond` holds, else 0 (SET) |
| `d_wen`, `d_rd` | the main register write: `d_rd` = r (or the loaded word) |
| `d_x2_wen`, `d_x2_sel`, `d_x2` | the second write: special register `d_x2_sel` = ALU y, y2, operand A or B |
| `d_load`, `d_store`, `d_size`, `d_signed` | memory, as stage 4 |
| `d_wdata` | the store data: operand A or B |
| `d_addr` | the address: `stackregs` addr, or ALU y |
| `d_sp_sel`, `d_sp_op` | `stackregs` (BASE = no change); its offset is operand B, its SET data r |
| `d_tmp_we`, `d_tmp_src` | TMP = operand A or B |
| `d_tl_we`; `d_th_we`, `d_th_y2` | TMPL = r; TMPH = ALU y2 or r |
| `d_tl_shl`, `d_tl_shr` | TMPL shifts left (DIVS) / right (MULS), ALU y2[0] coming in |
| `d_jump`, `d_cond`, `d_tgt` | a jump if the condition holds (TZ: operand B == 0), to operand A or ALU y |
| `d_trap` | CONS step 0: exception 4 when the ALU borrows (L > HLIM): a redirect to `d_imm` (the CONS) with `redirect_exc` = 1, `redirect_exc_n` = 4; it writes and stores nothing |
| `d_hl_we` | HLIM = r |
| `d_vec_we` | VEC = r (bits 9..0 dropped) |
| `d_vec` | INTR, EXC: a jump to {VEC[31:10], operand A[9:0]} with the push of R and R = `d_imm` |
| `d_hw` | an INTR injected for a device: taken only if `irq`, E and `irq_num` still say so and its line still asks (`irq_live`[k], k = `irq_num` - 16) (then E = 0, I = 1, its push on the interrupts' RSP, R = {the old I, `d_imm`[30:0]}); else no effect but a jump to `d_imm` |
| `d_ie` | E = 0 (CLRE), 1 (SETE, RTI) or r[4] (POPF) |
| `d_rti` | RTI: the jump to operand A (R) with bit 31 cleared, I = A[31] |
| `d_ralt`, `d_walt` | the register of stage 3 read / written (or the `stackregs` op's) is an i-name: the other bank (I xor it) |
| `d_lim_we` | PSPL, PSPH, RSPL, RSPH, LSPL, LSPH = r (one bit each) |
| `d_chk` | the stack check: bit 0 of the instruction's own push / pop / ENTER / LEAVE, bit 1 of a later pop of PSP (CONS, LPUSH step 0), bit 2 of a later pop of LSP (LPOP step 0). When it fails, nothing takes effect (`act` = 0) and a redirect goes back to `d_pc` with `redirect_exc_n` = 8 .. 13 |
| `d_wait` | WAIT: stage 3 holds (as a load-use wait, `forward`'s `hold`) until `irq` is 1 (through `irq_q`: two ticks after the line, one in the controller) |
| `d_pc` | the instruction's address (for the stack check) |

The table of control words for every instruction is in `stage3/execute_tb.v` (the
part that plays decode); the real decode will make the same.

- **VEC_RESET** (a parameter, 0xF000_0000 by default: the boot RAM): VEC after
  reset.
- `redirect_exc`, `redirect_exc_n`: an exception found in execute (CONS's, 4; a stack
  limit, 8 .. 13, which goes first).
  It goes with the redirect back to the failing instruction, through decode to
  fetch, which injects `EXC n` there (decode adds its own, exception 1).
- Outputs for cpu.v: `ie` (I) and `ie_off` (a device's INTR or CLRE is in execute: I
  may go to 0 at this edge), which keep fetch from injecting an INTR right behind one
  taken; `irq_ack`, `irq_ack_num`: a device's INTR is taken at this edge, for the
  interrupt controller's in-service bits.

### The interrupt controller (`irqc.v`)

Sixteen lines from the devices (levels), MASK, and the in-service bits ISR: the
processor is offered the line of the highest priority (lowest number) that asks, is
not masked, and is above every line in service (`irq`, `irq_num` = 16 + the line).
`irq` and `irq_num` come from registers (since 2026-12-11, see Timing), worked out
from the lines and ISR of this tick and the MASK after this edge: a MASK write counts
at once, a line or an EOI a tick later. `live` (`irq_live` in cpu.v) is the lines as
they are now; execute takes INTR 16 + k only while line k still asks, so a device
served in that tick is not interrupted for nothing. An INTR taken sets ISR at the
edge that also clears E, so the tick-old `irq` cannot start it twice.
`irq_ack` from execute puts the line in service; a write to EOI takes the highest
one in service out. So handlers can nest by priority (see isa.md). Registers: +0
PENDING, +4 MASK, +8 NUMBER, +12 ISR / EOI. A write must reach it once per access
(the I/O decoder gives it only the first tick).
- **go** = the instruction in execute takes effect at this edge (valid, no stall
  from stage 4, no load-use wait). The registers of stage 3 are written at that
  edge, so the next instruction sees them with no forwarding.
- A load-use wait sends a bubble into stage 4; a stall from stage 4 holds all.
- A jump taken goes out with go: `redirect`, `redirect_pc`, and the instruction
  coming in from decode at that edge is thrown away (`flush` into `forward.v`).
- `advance` tells decode that stage 3 takes its instruction.
- Size: about 2,300 LUTs, 510 flip-flops and the MULT36X36 (`make size-execute`).

Test: `stage3/execute_tb.v`: the register file (as it was before the block RAM: its own
copy, `regfile_async`, since this test bench plays decode tick by tick), execute, memory access and
writeback, with a memory of 1..4 ticks latency, on a random program of 20,000
instructions of the instruction set: all the stack ops (ROT, DROT as their two
steps), the ALU ops, LIT, MOVR and ADDR with the register file and with PSP, RSP,
FP, TMPL, TMPH and PC, and the jumps (CBR with all conditions, RET, EXEC, MOVR PC, T,
ADDR PC, T), each followed by an instruction a taken jump must throw away. A
reference runs the program one instruction at a time; every register write, every
jump, and at the end every register, the flags and the memory are checked.

Test of the LISP opcodes in a real program: `stage2/lisp_tb.v` runs `stage2/lisp.s`
(assembled into `lisp.hex`) through the whole pipeline: it builds a list with CONS,
the third CONS traps to a small GC handler that raises HLIM and returns, the CONS
then allocates; it sums the list with TTAG, CAR, CDR and TADD, untags the sum with
ASRI, checks TADD's V for a non-fixnum and changes a car with RPLACA. The registers,
the cells in memory, L, HLIM and RSP are checked at the end. `stage2/decode_tb.v`
runs the LISP opcodes in its random code too, with a GC handler at VEC + 16.

Test of interrupts and exceptions: `stage2/irq_tb.v` runs `stage2/irq.s` (assembled
into `irq.hex`) on two whole processors (`cpu.v`), one without interrupts and one with
two devices that interrupt at random (about 5,000 times). The program uses the flags
between instructions, calls, stack frames, CONS with its trap, a critical section
(CLRE .. SETE), a system call (INTR 48), an undefined opcode, EXC 3, and moves VEC
halfway. Both must end with the same registers and memory; every interrupt must be
handled once, none inside the critical section. The devices go through the real
interrupt controller (`irqc.v`); the handlers set I again while they wait, so device
0's handler nests inside device 1's (about 1,700 times), never the other way round,
and no handler is interrupted by its own device. (With the in-service blocking taken
out of the controller, the test fails thousands of times.)

Forwarding: the operand forwarded from `x_result` is taken only when `x_wen` is 1.
The choice is made a tick early from `e_wen`, but execute can still drop the write
(the end of UNEXT / NEXT2 / NEXT3, a CONS that does not trap, an INTR turned down);
then the operand is the older value. (Found by the random code of `decode_tb.v`: a
NEXT2 on T at the end of its loop gave the next instruction T - 1.)

**An UNEXT that goes on loads nothing** (fixed 2026-12-27). Forwarding was told `e_load` for
it, because it pops R when the loop ends; so the instruction right behind a predicted UNEXT
got R from before the countdown, and did not wait either (`x_load` was 0). An interrupt there
saved the old count and the loop ran once more: 11 to 47 extra passes in a million on the
board, and `MOVE` wrote a word too many. A loop whose first instruction reads R was wrong
every time. Now `execute.v` gives forwarding `e_load & !e_loop`; at the loop's end `x_load` =
1 makes the reader wait as before. `loop.s` (R read right behind the UNEXT, as operand A and
B) and `irq.s` (an UNEXT loop under interrupts) test it; both fail without the fix. On the
board with the fix: 13,000,000 passes of `FOR 1+ NEXT` with interrupts, none too many; the
loop that adds up R is right. 53.43 MHz (seed 1), for 42.

### Branch conditions (`stage3/cond.v`)

- `take` = 1 when the 4-bit condition holds for the flags: EQ NE CS CC MI PL VS VC
  (the 6502's eight; CS is also called HS, CC also LO), HI LS GE LT GT LE (the
  compares after a CMP), A (always), TZ (T == 0, whatever the flags; `tz` comes
  from operand B, where decode puts T for a jump). From 0x0 to 0xD each odd code is
  the opposite of the even one before it.
- No clock: it reads the flags register as it is, so a branch right after the
  instruction that set the flags sees them.
- Jumps redirect fetch from execute. Decode works out the target address (it has
  the PC from fetch) and passes it on port A as a constant; execute checks the
  condition and, when it holds, redirects fetch to operand A. A taken jump costs 2
  ticks (the two instructions behind it are thrown away).
- CJMPL (0x41) jumps within its own line, which is in fetch's buffer: no memory
  access. CBR (0x81) branches relative to the next instruction, -2048 .. +2047
  bytes, CBRL (0xC1) +-512 KB; to another line it costs the fill too. RET (0x01)
  jumps to R (operand A, forwarded) and pops the return stack into R. EXC (0x1F)
  jumps to R and puts the address after it into R (operand B, a constant).
- Counted loops (UNEXT 0x48, NEXT2 0x88, NEXT3 0xC8, `d_loop`): the counter on
  operand B, 1 on A, the ALU makes counter - 1; the target comes in `d_imm`.
  Execute branches when the counter (operand B, the `tz` compare) is not 0, and then
  writes counter - 1 and drops the load and the `stackregs` op; when it is 0 there
  is no branch, and the write is only that of the load (R popped, for R as the
  counter). So the adder is not on the path to `redirect`.
- Calls (JSRS 0x42, JSR 0x82, JSRL 0xC2) always jump and their destination is
  known in decode, so **decode redirects fetch** for them, as it issues the call:
  1 tick (only the instruction in fetch's output is thrown away). Execute then does
  the push of R and R = the return address (operand A, a constant from decode).
  The jumps (JMPS 0x43, JMP 0x83, JMPL 0xC3) go the same way, with nothing for
  execute to do.
  Fetch's redirect: from execute or from decode; when both come in the same tick,
  execute's wins (it is from the older instruction, and it throws the call away).

Test: `stage3/cond_tb.v`: every condition with every combination of the flags and
of T == 0, and
the compare conditions after CMP's flags against integer compares (edge values and
100,000 random pairs).

### TMPL and TMPH (`stage3/tmplh.v`)

- Two visible 32-bit registers next to the ALU, together a 64-bit value {TMPH,
  TMPL}. For DIVS, TMPL shifts left with the quotient bit (the ALU's `y2[0]`)
  coming in (`sh_l`, `sh_bit`), and TMPL[31] goes into bit 0 of the new T. For MULS,
  TMPL shifts right with the ALU's `y2[0]` coming in at the top (`sh_r`), and TMPL[0]
  is the ALU's carry in (add S or not). Special opcodes read them (into a register, through the result) and
  write them (from an operand).
- In execute, so the next instruction always sees what the one before wrote: no
  forwarding. Written as the instruction leaves execute (`en`); `we_l`, `we_h` say
  which. Reset clears them.
- Visible, so an interrupt handler that uses them must save them (unlike TMP).

Test: `stage3/tmplh_tb.v`: the registers against a model, then with the ALU:
5,000 64 / 32 divisions with DIVS (33 steps), divisors up to 0xFFFFFFFF; and 5,000
32 x 32 multiplies with MULS (32 steps), half of them adding a start value of T.

### TMP (`stage3/scratch.v`)

- The internal scratch register: written by step 0 of ROT / DROT as it leaves
  execute (`en`: valid, no stall, no load-use wait), read by step 1, which is always
  the very next instruction in execute. So it needs no forwarding.
- Not in the register file, no selector: no instruction can reach it.

### Forwarding (`stage3/forward.v`)

Decode reads the registers a tick before execute uses them. An older instruction
that has not written its register back yet then gives execute the value:

| when decode read, the older one was in | when execute runs, it is in | execute takes it from |
|----------------------------------------|-----------------------------|-----------------------|
| stage 5                                | written                     | (the register file passes it through to decode) |
| stage 4                                | stage 5                     | `w_*` (writeback) |
| stage 3                                | stage 4                     | `x_*` (stage 3's outputs) |

- The youngest wins: `x_*` before `w_*`, then the value decode read.
- **Worked out a tick early:** which write each operand comes from is decided in
  decode's tick, while the instruction is still in decode, and kept in registers
  (`from_x`, `from_x2`, `from_w`, `from_w2` for each operand). The instruction in
  execute now will be in `x_*`, the one in `x_*` now in `w_*`. Execute only switches
  a multiplexer. Whether `x_result` may be taken (the instruction there is not a
  load) is worked out a tick early too, from `e_load` (`a_fxr`, `b_fxr`), so `x_load`
  is not in the operands' path. While execute holds, the registers move with the pipeline: a stall
  from stage 4 keeps `x_*` and drops `w_*`; a load-use wait moves the load from
  `x_*` to `w_*`.
- Both writes of an instruction are forwarded: the main one (`x_rd` / `w_sel`) and
  the second one to a special register (`x2_*` / `w2_*`). Within one instruction
  the main write wins, as in the register file.
- `forward.v` holds stage 3's operand registers and gives the ALU `e_a`, `e_b`.
- **Load-use:** a load's value is known only at the end of stage 4. When execute
  needs the register of a load in stage 4, `load_use` is 1: stage 3 holds and sends a
  bubble into stage 4 (`x_valid` = 0). A tick later the value is on `w_*`.
- **WAIT:** `hold` from execute (a WAIT waiting for a device) holds stage 3 the same
  way as a load-use wait (`load_use` = 1, bubbles into stage 4).
- **Holding:** while stage 3 holds (stall from stage 4, or load-use), the operand
  registers take the forwarded values every tick, so a value forwarded once stays
  even after its instruction has gone.
- `advance` = no stall from stage 4 and no load-use: stage 3 takes decode's
  instruction at the edge (and decode moves on).
- Decode says with `d_a_use` / `d_b_use` whether an operand comes from a register.
  Only then is it forwarded and can it cause a load-use wait. When it is 0 the value
  stays as decode gave it: a constant made by decode (e.g. the n of LIT), or an
  unused operand. So constants go from decode to execute on port A or B as values,
  as if from a register: there is no separate path for them.
- Not forwarded: the regfile's direct outputs `t`, `s`, `r`, `l` (instructions read
  T, S, R, L through port A or B), and PSP, RSP, FP (they live in stage 3).

Test: `stage3/forward_tb.v` runs a small pipeline of the real register file,
forwarding, memory access and writeback, with a made-up ALU and a memory of 1..4
ticks latency, on 20,000 random instructions using only r0 .. r3, T and S, so nearly
every one depends on the one before. Among them: constants on port A with
`d_a_use` = 0 and a random register field, loads with a second write (often exactly
DROP), two-write instructions without memory, two-step pairs that carry a value
through the real TMP, and counted loops (since 2026-12-27) whose end drops the write or
turns it into a load. Instructions coming from decode are thrown away at random (`flush`),
and one that reads no register is held at random (`hold`, as a WAIT). `hold` is right only
for such an instruction: one that reads a register, held right behind a loop that ended
without its write, would take the dropped value from `w_data`. WAIT reads none. Every register write and the memory at the end are checked
against a reference running one instruction at a time.

### The stack cache (`stage3/stackcache.v`)

(2026-12-26) The 16 words the stack instructions stored last, in LUT RAM. A pop looks its
word up in execute; when it is there, the pop goes to stage 4 as an instruction with a
result (`x_load` = 0): no bus, no MEMWAIT, no load-use wait. Before, every load waited at
least 1 tick, a cache hit too, unless the store buffer had its word.

- **Lookup:** every load of a word at an address from `stackregs` (`e_addr` = 0: pops,
  LEAVE, `LDR` from PSP / RSP / FP / LSP or a register). Not the loops' pop of R (UNEXT,
  NEXT2, NEXT3), bytes, halfwords, or `LDR3` (its address comes from the ALU).
- **Filled** by whole words that stack instructions store (pushes, ENTER, `STR` to PSP /
  RSP / FP / LSP), as they are in stage 4. Every store goes to memory as before, so nothing
  is ever written back. Any other store empties the slot if it may hold that word (bits
  13..6 compared, with a second copy of that part of the tag).
- **A pop right after its push** (the push is in stage 4) is no hit: the store buffer
  answers it, as before.
- **The slot** is address bits 5..2 with bits 10 and 9 mixed into the upper two. FORTH's
  stacks start at `FFC`, `BFC`, `DFC` and `3FC` (`../forth/memory.md`): by bits 5..2 alone
  their tops would share slots. Now each starts in a quarter of its own.
- **Never in it:** the SDRAM from 0x780000 up (the blitter writes there without the
  processor), the block RAM, the I/O.
- **Timing:** the hit goes only into `x_load` and forwarding's `a_fxr` / `b_fxr`;
  `x_result` is picked by `e_sc`, a register.
- **The counters:** a pop it answers counts in LOADS and in FORWARDS.
- `STACKC` = 0 (`make board STACKC=0` in `../computer`, after `make clean`) leaves it out.
- **Proved** (`make prove` in `stage3`, yosys, by induction): for every address and every
  sequence of stores, a hit gives the word stored last. The proof covers `stackcache.v`,
  not its wiring in `execute.v`; that is what the test benches check.
- **Tested** (2026-12-26): execute_tb, lisp_tb, lith_tb, loop_tb, irq_tb, minmax_tb pass.
  `execute_tb` failed at first, because of its own memory: 1 KB where addresses wrapped, so
  many addresses named one word, which the SDRAM never does. Every address is a word of its
  own there now, and PSP and RSP are mostly set to a small part of the SDRAM. Its 20,000
  instructions: 39,513 ticks without the stack cache, 35,672 with it (-9.7 %; memory
  stalls 10,504 -> 6,832), 1,495 loads answered. Three faults put into the wiring and the unit
  on purpose all made it fail. `computer_tb` passes too, but says nothing about the stack
  cache: the boot loader's stacks are at 0x7FFE00, where it is off (the same 108,437 ticks
  with and without it). FORTH's stacks are where it works: `make test-quick` in `../forth`,
  stopped by hand after hours, before the banner: of the first 1,320,000 loads (the loader
  and FORTH's start, which compiles the editor) the stack cache answered 36,733 (2.8 %), and
  none differed from the word stored last at its address. The test has not come to its end,
  with or without the stack cache. On the board (2026-12-27) FORTH runs with the stack cache.
- **Gain**, measured on the board (2026-12-27): `PERF` in FORTH, the same kernel, bitstreams
  with `STACKC` = 1 and 0, both seed 1, 42 MHz. The three that print a number (sieve, Fibonacci, GCD) print the same.

  | program | ticks without | with | fewer |
  |---|---|---|---|
  | prime sieve, 8192 flags | 925,724 | 763,847 | 17.5 % |
  | Towers of Hanoi, 12 discs | 645,205 | 537,291 | 16.7 % |
  | bubble sort, 300 numbers | 3,783,705 | 3,169,511 | 16.2 % |
  | Fibonacci of 20, recursive | 342,837 | 309,973 | 9.6 % |
  | GCD of 17,641 pairs | 6,544,309 | 6,236,393 | 4.7 % |
  | EVALUATE of a short text, 200 times | 18,884,151 | 18,845,805 | 0.2 % |
  | WORDS (waits for the serial line) | 4,735,649 | 4,739,021 | none |

  The gain is in MEMWAIT, and in LUWAIT for the loops that use a popped value at once. The
  interpreter's loads go to the dictionary, not to the stacks. This build: 17,171 LUT4 with,
  16,925 without; 102 and 87 RAM16SDP4; `cpu_clk` 53.43 and 57.71 MHz (one seed each).
- **Size** (yosys, the whole computer): 13,703 -> 13,807 LUT, 87 -> 102 RAM16SDP4, ALU
  and block RAMs unchanged. nextpnr: 17,151 LUT4 (82 %, was 81 %); seeds 1 .. 4
  place and route at 42 MHz, `cpu_clk` 56.80, 54.72, 55.70, 55.97 MHz (54.87 before, the
  default seed). The stack cache is on the critical path with seed 2 only.

### Stage 4: memory access (`stage4/memaccess.v`, `stage4/membus.v`, `stage4/bram.v`, `stage4/memsys.v`)

- `memaccess.v` takes stage 3's output registers `x_*`: `x_load` / `x_store`,
  `x_size` (00 = byte, 01 = halfword, 10 = word), `x_signed` (sign- or zero-extend
  a byte or halfword load), `x_addr`, `x_wdata`, `x_wen`, `x_rd`, `x_result` for the
  register write, and `x2_wen`, `x2_sel`, `x2_data` for the second write (a special
  register, passed straight on). It drives the memory bus (`d_sel`, `d_we`, `d_be`, `d_addr`
  (32 bits), `d_wdata`, `d_rdata`, `d_ready`, the cache's handshake) from `x_*` or
  the store buffer, and holds stage 3 with `stall` while a load waits.
- **The store buffer** (2026-12-12), one entry (`sb_addr`, `sb_be`, `sb_wdata`): a
  store to memory (SDRAM or block RAM, not the I/O) does not wait for the bus.
  Stage 4 takes it into the buffer and goes on at once; the bus sees it from `x_*`
  in its own tick and from the buffer after that (the same values, so the access
  starts at once and is held until `d_ready`, and no slave answers in an access's
  first tick). A store while the buffer is full waits for it. A load of a word the
  buffer holds, all of whose bytes the buffer has, takes them from it (forwarded: no
  bus, no wait). Every other load, and a store to the I/O, waits until the buffer is
  empty: memory sees the accesses in program order. Stage 4 (the buffer too) has the
  bus before fetch, so a line fetched after a store reads it. `stall` stays
  `early | (wants_bus & ~d_ready)`: d_ready enters only at the end, as before.
  An access waiting behind the buffer is the bus's guess for the cache's early tag
  (`q_wait`, `q_addr`, ahead of execute's `n_mem`).
- A store puts the byte or halfword in every lane and picks the lanes with `d_be`;
  a load takes its lane out of the word. Halfwords ignore address bit 0, words bits
  1..0: they are set to 0 on `d_addr`, so the bus sees an aligned address.
- It gives stage 5 `m_valid`, `m_wen`, `m_rd`, `m_data` (the data loaded, or
  `x_result`), and `m2_wen`, `m2_sel`, `m2_data`. While it waits for the bus
  `m_valid` is 0. No redirect: nothing after execute throws instructions away.
- `membus.v` is the memory bus. Two masters: stage 4 (words) and stage 1 (lines,
  its `line_*` port). When both ask in the same tick stage 4 gets the bus; an access
  going on is never broken off. Three slaves picked by the address map: the cache
  (`c_*`, with the new `cpu_rline` output of `cache.v`, the whole line of a read),
  the block RAM (inside the bus) and the I/O (`io_*`, 32-bit, same handshake).
  Since 2026-12-15 (to save LUTs, 499 -> 403) the 128-bit line is the block RAM's or
  else the cache's; the I/O word and the 0 of an address with nothing go only to
  stage 4's `d_rdata`, which reads exactly as before. So a fetch from the I/O range or
  from nothing gets the cache's line of that moment, not the I/O word or 0 (no
  program runs code there). Proved with yosys `sat -tempinduct`: `d_rdata` and every
  other output equal at all times, `line_data` whenever a line from the SDRAM or the
  block RAM is handed over.
- `bram.v`: the mapped block RAM, 64 bits wide with byte enables; it reads a line
  in two halves (low, then high) and hands it over whole, so fetch can run a program
  from it. 4 KB = 2 block RAMs (a 128-bit line would take 4 side by side whatever the
  depth: a block RAM is at most 36 bits wide). Answers 2 ticks after sel (until
  2026-12-13: 8 KB, 4 block RAMs, 128 bits wide, 1 tick). It can be loaded with the
  FPGA from a `$readmemh` file of 64-bit rows (parameter `BRAM_INIT`).
- A cache hit takes 2 ticks, a block RAM access 3, so every load that comes here stalls at
  least 1 tick (one the stack cache answers does not come here as a load); a store does not stall while the buffer is free. The cache's tag is read a
  tick early, for the access the bus guesses comes next (`c_hint`); a wrong guess
  adds 2 ticks (see Timing).
- The cache (2026-12-15: 2-way set-associative, 256 sets of 2 lines, LRU; before:
  direct-mapped, 512 lines) is still 8 KB in 5 block RAMs: both ways' data in one
  512 x 128 RAM, the way read picked by the early tag; the two tags and the LRU bit
  of a set in one 27-bit word. Addresses equal mod 4 KB share a set; the FORTH
  memory map keeps its busiest parts in sets of their own (`../forth/memory.md`).
  A miss on a dirty line costs no tick more: the old line is read in S_CHECK and goes
  out from the data RAM's output, with no register of its own (2026-12-20).
- The screen's region (2026-12-20): a write there no longer reads its line. The
  write-combining buffer keeps 16 bytes and which of them were written, and the SDRAM's
  DQM masks the others (`sdram.v`, `wbe`). The cache may give only the region's line it
  read last, until the blitter writes. A miss elsewhere leaves the pending line alone.
  `cpu_ready` is one register now (`rdy_q`).
  The first version took about 150 LUTs more and did not place (17,327 LUT4 + 2,484 ALU).
  So the cache was made smaller: the tags and addresses are compared once, in S_IDLE,
  not again in S_CHECK; `evict_line` and the SDRAM controller's `rline` (128 bits each)
  are gone, a line read goes into the data RAM word by word as it comes; in `sdram.v` an
  access counts in 10 bits, not 16. By YoWASP's yosys 0.72 (the whole computer, LUT + ALU):
  16,081 before, 16,004 now, 270 flip-flops fewer.
  **No byte enables on a 36-bit block RAM:** a version whose data RAM wrote single bytes
  with them placed and met its timing, but on the board the memory came out wrong (the
  toolchain's byte enables are the suspect: the same source passes both cache tests). The
  data RAM is now four RAMs of 32 bits, each written a whole word at a time.
  Tests: `cache_tb` (its blitter inputs are tied now: left open, they made it fail),
  `cache_mix_tb` (new: the processor, the video unit and the blitter at once; 650,000
  accesses with three seeds; also with a block RAM that reads garbage where it is written
  in the same tick), `computer_tb` (it reads the counters on the DSPs now: PASS, they
  add up).
  On the board (2026-12-20, Stefan's Windows build, `cpu_clk` routed 57.29 MHz), 128 KB of
  the region, ticks before -> after: one byte in each line 357,471 -> 258,261 (-28 %),
  words in a row 918,347 -> 839,442 (-9 %), read and write back 1,111,322 -> 1,031,731
  (-7 %). The wait for the store buffer (SBWAIT) is about 9 .. 13 ticks a line now, 20 ..
  23 before: what is left is the pending line going out when the next one begins.

- `memsys.v` is the memory system that stage 4 and fetch reach: the bus (with the
  block RAM) and the cache with the SDRAM controller under it, on the SDRAM range;
  the I/O port (`io_*`) and the video port (`vid_*`, row bursts straight from the
  SDRAM, ahead of the cache) go out to their devices; the SDRAM pins too.
  Parameters: `CLK_MHZ` (42), `CAS`, `RD_LAT`, `EXT_CLK` (0; see below), the cache's
  size and write-through region, the block RAM's base, size and `BRAM_INIT`.
- At 42 MHz the inverted clock is enough for the SDRAM (up to about 60 MHz, sdram.v):
  `EXT_CLK` = 0, no second clock. (At 63 MHz it would need `EXT_CLK` = 1, a
  phase-shifted clock on `clk_sdram` and `RD_LAT` to go with it, found on the board.)

Tests, run with `make test` in `stage4`:
- `memaccess_tb.v`: the bus played by a model with 1..8 ticks latency (with the
  store buffer: stores go on at once, loads read them back, forwarded or not).
- `membus_tb.v`: both masters at once against a cache model, an I/O model and the
  real block RAM; checks every read, the priority, and that no access is broken off.
  Fetch reads the SDRAM and the block RAM only (no I/O, no empty range).
- `memsys_tb.v`: the memory system with the real cache and SDRAM controller and the
  SDRAM model, at 42 MHz: stage 4 (random reads and writes, words and bytes, in four
  SDRAM regions far apart so lines are evicted all the time, one write-through, the
  block RAM, the I/O, the unmapped space), fetch (random line reads) and video row
  bursts all at once; every read checked, everything read back at the end; the
  model checks the SDRAM's timing and refresh.

`make size` in `stage4` shows what the bus and block RAM take on the chip.

### The performance counters (`perf.v`)

Ten 32-bit counters, at 0xFFFF_0C00 (in the I/O decoder, `../computer/iodec.v`):
+0 CTRL (bit 0 RUN, 1 after reset; a write with bit 1 = 1 clears them all), +4
TICKS, +8 STEPS, +12 MEMWAIT, +16 LUWAIT, +20 EMPTY, +24 JUMPS, +28 LOADS, +32
STORES, +36 FORWARDS (loads the store buffer or the stack cache answered), +40 SBWAIT. Every tick counted is exactly one of STEPS (an
instruction, or a step of one, goes from execute to stage 4), MEMWAIT (stage 4
holds), LUWAIT (load-use or WAIT) and EMPTY (execute has nothing), so they add up to
TICKS. The events come from cpu.v (`perf`, 9 bits) through a register: the counters
add nothing to the pipeline's paths.

On the DSPs (2026-12-15): each counter is the output register of an ALU54D, the
54-bit adder of one DSP macro (q <= q + event, `perf_add54`), so the counters are
exact at every tick and take no LUTs of their own; what is left in LUTs is their read,
the mux of the ten (yosys 0.33 alone: 283 LUT4, 10 ALU54D, no carry cells, no
distributed RAM). They take 10 of the chip's 24 DSP macros. (Before: 5-bit
pre-counters emptied one a tick in turn by one 32-bit adder into totals in RAM16SDP4,
176 LUT4, 105 carry cells and 8 RAM16SDP4, up to about 10 events behind until
stopped.) A clear drops the events of its own tick. FORTH: `PERF-START`,
`PERF-STOP`, `PERF@`, `.PERF`, `PERF` (`xt PERF` runs a word and shows the counts;
editor.fs). Test: `perf_tb.v` (`make test-perf` in cpu) against ten plain counters,
with reads, a clear and a stop. In the computer by default since 2026-12-16 (on the
DSPs they fit: 16,832 LUT4, 81 %); `make board PERF=0` (in computer) leaves them out.

### Stage 5: writeback (`stage5/writeback.v`)

- Takes stage 4's output registers `m_valid`, `m_wen`, `m_rd`, `m_data` and drives
  the register file's write port W in stage 2: `w_en = m_valid & m_wen`,
  `w_sel = m_rd` (the 6-bit selector: r0 .. r31, or T, S, R, L), `w_data = m_data`;
  and port W2: `w2_en = m_valid & m2_wen`, `w2_sel = m2_sel`, `w2_data = m2_data`.
- No registers of its own: the register file writes at the end of the tick and
  passes the value through to decode in the same tick.
- `w_*` and `w2_*` also go to execute for forwarding.
- Never stalls. PSP, RSP and FP live in stage 3 and are not written here.

Test: `stage5/writeback_tb.v`, with the real `stage2/regfile.v`, run with
`make test` in `stage5`.

## Timing

Target clock: **42 MHz** (23.8 ns), 126 / 3 (see Clocks). 63 MHz (126 / 2,
`make board CPU_MHZ=63` in `computer`) does not route yet (below).

**2026-12-12, towards 63 MHz.** The Windows OSS CAD Suite build at 42 MHz had routed
`cpu_clk` at 56.12 MHz (17.82 ns, 9.85 of it routing). Its critical path ran from
execute's `x_load` through the memory bus (`owner`, `grant`, the address decode:
`io_sel`) into the I/O decoder, on into a device's combinational ready (the video
unit's register decode, the flash's, the serial port's) and back to the clock enable of
`io_rdata`: the processor and the devices in one tick. Changes:
- the I/O decoder (`../computer/iodec.v`) takes the request into registers (`q_*`, the
  device decoded one-hot before the register): the devices see only registers; their
  answer is picked by an AND-OR, not a priority chain. An I/O access takes a tick more.
- the clock (`../computer/pll.v`): `CLKOUTD` (SDIV 2) of the display's rPLL, 63 MHz,
  in step with 126 MHz; `CPU_MHZ` = 63 in `top.v` and the Makefile (nextpnr `--freq 63`).
- everything that counts ticks takes `CLK_MHZ` (`../computer/computer.v`): the serial
  ports' and the keyboard's DIV (547), the sound's DIV (10: 49,219 Hz), the keyboard's
  timeouts, the timers' FREQ, the RTC's I2C, the SDRAM's timing in ticks; the SD
  card's SPI master (`../sdcard/sdcard.v`) stretches DIV by 1.5 so the card keeps the
  rates of 42 MHz (the programs write the same DIV); the flash runs at 31.5 MHz.

Checked in simulation: `computer_tb` (boots from the flash, the card and the serial
port, the screen, the sound, the SDRAM's timing; at 42 MHz, the clock of its models),
`iodec_tb`, `sdcard_tb` at 42 and 63 MHz. Size: +50 .. 90 LUT4 (85 .. 86 %; ABC moves
the count by about 50 from run to run), +40 ALU (the card's DIV stretch, the SDRAM's
counters at 63 MHz), +70 DFF. YoWASP's nextpnr 0.11 (`--freq 63`) placed the design before
these changes at 17,777 LUT4 (seed 1: routed 76.45 MHz, its critical path execute's
ALU -> the condition, 13.1 ns). With them it found no placement with seed 1 (the chip
is at the placer's limit; see the LUT reserve in Open points); seed 2 placed and routed:
`cpu_clk` **70.24 MHz**, PASS at 63 (the pixel clock 96.3 MHz). Its critical path
(14.2 ns, 7.2 of it logic) is the processor's own: a limit register of stage 3
(`lim[5]`) -> the condition (`cnd`) and the ALU -> decode's register-file bypass
(`byp_b`); the I/O path is gone. YoWASP's numbers run 25 .. 35 % above the Windows
build's (76.45 against 56.12 MHz on the same sources), so there 63 MHz may still fail:
the Windows build decides (`make seeds`).

The Windows build then placed none of six seeds (17,856 LUT4, 86 %): the chip's limit,
which the 42 MHz build at 17,777 had only just been under. So the LUT reserve was taken
(see Open points): 17,622 LUT4 (84 %); YoWASP places it with seeds 1 and 2 (seed 1 had
failed even before the changes). The timers lost two of their three 32-bit subtractions
(`../timer/timer.v`: 64 ALU fewer, 32 LUT more).

The Windows build with the reserve: all six seeds placed (17,622 LUT4) and routed, but
at 53.46 .. 58.49 MHz for `cpu_clk` (seeds 1 .. 6: 56.72, 58.49, 56.68, 55.96, 57.39,
53.46), FAIL at 63. The critical paths, 17.1 .. 18.7 ns, 9 .. 10.7 of it routing, are
all execute's own, the ones of "Earlier" below, now without the I/O in front:
- a forwarded operand (`b_fw2`, `a_fw`, the register file's W2) -> the ALU's adder ->
  the CONS trap / the loop's test / the stack check -> `act` -> the clock enable of the
  stack registers (`stack.p0`), through fetch's exception number (seeds 1, 4, 6);
- the ALU's op -> the adder -> the flags (`cnd.f`, seeds 3, 5);
- `x_wen` -> forwarding -> the ALU -> `x_result` (seed 2).
These are the one-tick paths of a stage that forwards, adds and decides in the same
tick: 63 MHz would take execute split in two (a deeper pipeline), not another cut. So
the computer stays at **42 MHz** (`CPU_MHZ` = 42, the default). What came with the try
stays: the I/O decoder's registers, the LUT reserve (84 % of the LUTs instead of 85 %)
and the timers' smaller counters. The paths named below (the stall network, the stack check, decode) were
each about 17 .. 18 ns there at 42 MHz and may now come first.


**2026-12-11, the whole computer** (`make board`). The Windows OSS CAD Suite build
gave 51.07 MHz for `cpu_clk`; its critical path (19.6 ns, 10.2 of it routing) began
in the interrupt controller: ISR -> the priority logic (two adders: `top`, `top - 1`)
-> `irq` / `irq_num` -> execute's INTR check (`refuse`) -> `act` -> the enables of
stage 3, ending on the stack limits (`lim[0]`), with a 1.9 ns route across the chip.
Two changes:
- `irqc.v` gives `irq` / `irq_num` from registers (the priority with one subtraction,
  `~isr & (isr - 1)`); execute checks the live line (`irq_live`) before it takes an
  INTR (see the interrupt controller);
- the limits, HLIM and VEC are written without `act` (their writers never push, pop
  or come from a device: see execute.v).

Measured with yosys 0.71 / nextpnr-himbaechel (YoWASP), the same sources, default
seed, routed: `cpu_clk` **71.95 -> 79.35 MHz** (after placement, before routing, the
estimates were 50.38 -> 66.92 MHz: only the routed numbers count). The critical path
is now execute's own: forwarding -> the ALU's adder -> the condition (`cnd`) -> the
jump. Tests: irq_tb (8,231 INTR taken, 147 turned down, 3,990 nested),
execute_tb, lisp_tb, lith_tb, loop_tb, iodec_tb pass.

With the Windows OSS CAD Suite (`make board`, the routed numbers, the last of the two
"Max frequency" blocks in pnr.log; the first is only the estimate after placement):
`cpu_clk` **51.07 -> 54.53 MHz** (the pixel clock 63.6 -> 67.3 MHz), so 42 MHz has
about 30 % to spare. Its critical path (18.3 ns, 8.8 of it routing) is now the stall
network: the cache's tag RAM -> hit / `through` -> the memory bus's owner ->
`mem_stall` / `advance` -> execute's holds (`irq_q`, `e_wait`) -> fetch -> decode's
next step. The interrupt controller and the stack limits are off it.

**2026-12-11, the cache's tag a tick early** (`../cache/cache.v`, timing). The hit is
worked out in S_IDLE and `cpu_ready` comes from registers (`hit_q`, `wtw_q`), so the
tag RAM's output (2.3 ns) and the compare leave the stall path; a hit still takes 2
ticks. The tag RAM reads, while no access starts, the line of the access that comes
next as the bus guesses it (`c_hint`, membus.v: a master waiting for the bus, else
stage 3's load or store, `n_mem` / `n_addr` from execute, the address x_addr gets,
else fetch's PC). A wrong guess costs 2 ticks (S_CHECK answers nothing, S_IDLE again);
after a fill the line is known (`filled_q`). Tests: cache_tb (half the guesses right,
half random), membus_tb, memsys_tb, computer_tb pass; in computer_tb 107 of 37,331
cache accesses had a wrong guess (0.3 %). YoWASP, default seed, routed: 79.35 -> 68.46
MHz, the critical path in execute (the stack registers -> forwarding -> the
condition, 14.6 ns), not the memory path: with one seed that is within the placer's
spread. The Windows OSS CAD Suite (`make board`, routed): **54.53 -> 58.63 MHz**
(the pixel clock 67.3 -> 67.1 MHz), so 42 MHz has about 40 % to spare.

Its critical path now (17.1 ns, 9.3 of it routing) is the stack check: the I flag
(`in_r`, which bank of PSP / RSP and of the limits is in use) -> the banked pointers and
limits -> the comparisons (`ovf_p` .. `unf_l`, 30-bit) -> `sn` / `strap` -> `act` -> the
enables of the registers of stage 3 (here LSP), with fetch's exception number
(`exc_n`) in between. A way to shorten it: work the comparisons out a tick early (the
pointers and limits are registers), or let the stack exception come a tick later.

**2026-12-12, the store buffer and the performance counters** (stage 4, `perf.v`).
Measured in simulation, the same programs: `execute_tb` (20,000 instructions)
46,792 -> 39,941 ticks (-15 %), its memory stalls 17,700 -> 10,849; `irq_tb`
1,370,495 -> 1,238,317 ticks (-9.6 %). Two fixes to the cache's early tag came with
it: the tag RAM reads the access's own line until the access ends (not only in
S_IDLE: a store waiting for a flush of the pending line got a wrong guess), and a tag
written at the edge where the same line is read is taken from the write (`wd_q`:
store after store to one line). In `computer_tb` the wrong guesses went from 107 to 0
of 37,331.

The chip is nearly full. LUT4 (YoWASP's nextpnr): 17,888 (86 %) before, 18,041 (87 %)
with the store buffer (+150), 18,467 (89 %) with the counters too (+430, the 8
RAM16SDP4 of their totals included). That nextpnr found no placement at 87 % or 89 %
(three seeds; at 86 % it did); the Windows build decides. `make board PERF=0` (in
computer) leaves the counters out (`computer.v` parameter `PERF`, `chparam`). Where
the LUTs are (yosys, not flattened): execute 1,800, the ALU 1,630, the decoder 1,480,
video 1,090, audio 970, the stack registers 940, the register file 920, sprites 810,
the cache 730, keyboard 570, HDMI 570, iodec 520, forwarding 510, the bus 490.

Neither placed on Stefan's Windows build either. So, the same day, two trims taken
over from flo64 made room: r0 .. r31 in block RAM (2 BSRAM, now 46 of 46; frees 32
RAM16SDP4, which the chip builds of its LUTs) and ABS, MIN .. MAXU as two sequencer
steps (the ALU's compare-and-select and negate gone). With the store buffer and
without the counters (`PERF` = 0, now the default): LUT4 17,675 (85 %), ALU 2,814,
RAM16SDP4 77, BSRAM 46; YoWASP's nextpnr places and routes it: `cpu_clk` 68.91 MHz
(placement estimate 53.29), the pixel clock 89.5 MHz. With the counters (`make board
PERF=1`): 18,074 LUT4 (87 %), no placement. On the board (Stefan's Windows build, routed): `cpu_clk`
52.78 MHz (58.63 before the store buffer and the trims; placement estimate 41.0), so
42 MHz still has about 25 % to spare; it boots from the card, FORTH runs. Around 17,800 LUT4 is where the placer
starts to fail. Tests: `regfile_tb.v` (new: 200,000 random ticks, the selectors of
the next tick, writes at the edge of the read), `minmax_tb.v` (new: ABS, MIN .. MAXU
through the whole pipeline, minmax.s by hand), alu_tb, execute_tb, lisp_tb, lith_tb,
loop_tb, irq_tb pass. (`decode_tb` and `sequencer_tb` failed then, before these changes
too: they were out of date since earlier opcodes. Up to date again, and passing, since
2026-12-27, with `fetch_tb` and `forward_tb`.)

**2026-12-15, adders and the shifter on the DSPs.** The chip has 24 DSP macros (each
two 18 x 18 multipliers and one 54-bit adder, ALU54D); MUL and the sound's volume used
3 of them. Now also: the ALU's shifts on a second MULT36X36 (see the ALU), the two
timers' counts (`../timer/timer.v`), three adders of the blitter
(`../display/blitter.v`) and, with `PERF` = 1, the ten performance counters, on
ALU54Ds. Synthesized by yosys 0.33 (`synth_gowin -nowidelut`, the whole computer,
`PERF` = 0): LUT4 37,650 -> 37,391, ALU 2,884 -> 2,680 (yosys 0.33 counts far more
LUTs than Stefan's newer yosys; the difference is what counts: about 460 LUTs and
carry cells fewer), 5 ALU54D, 2 MULT36X36. Alone: ALU 987 -> 814 LUT4, timers 614 + 128
ALU -> 428 + 0, blitter 341 + 131 -> 314 + 50. Each ALU54D is behind a small wrapper
(`perf_add54`, `timer_add54`, `blit_add54`): `yosys -D FLO32_NODSP` puts the same in
LUTs again. Not yet placed and routed (Stefan's build decides): the shifts now go
through a multiplier as MUL does, so their path is about as long as MUL's.

On the board (Stefan's Windows build, 2026-12-16, nextpnr routed): without the counters
16,517 LUT4 (79 %), 2,526 ALU, 43 BSRAM, 5 ALU54D, 2 MULT36X36, 2 MULT18X18; `cpu_clk`
52.85 MHz (best of four seeds 54.61). With them (`PERF` = 1, now the default): 16,832
LUT4 (81 %), 15 ALU54D, `cpu_clk` 57.86 MHz; it boots and `xt PERF` works.

**2026-12-15, LUTs.** On this chip an ALU (carry) cell takes a LUT's place, so the
fill is LUT4 + ALU: 17,370 + 2,710 = 20,080 of 20,736 (97 %) on Stefan's build of
that day. Where the logic is (yosys, LUT + ALU, flattened inside each block): the
processor about 7,900 (decode with both decoders 1,900, execute 1,700, the ALU 1,300,
the stack registers 940, the register file 825, forwarding 510, the bus 500, fetch
450, memory access 320), video 1,090 + sprites 810, audio 870, the cache 730 + SDRAM
390, keyboard 690, iodec + irqc 680, Ethernet 600, HDMI 570. Two trims, both proved
equal to what they replace: the decoder's constants from shared sources (-216) and
the stack registers with three adders instead of six (-124); the whole design (yosys,
flattened) 16,307 -> 15,944 LUT + ALU; Stefan's build: LUT4 17,370 -> 17,010, ALU
2,710 -> 2,636 (fill 97 % -> 94.7 %), `cpu_clk` routed 57.79 MHz. Then two more: the
ALU (LSL64 .. ROR64 dropped, DIVS and MULS on the main adder: 1,303 -> 1,218) and the
bus's read path (499 -> 403), both proved equal where it matters (see their
sections); the whole design (yosys, flattened) 15,944 -> 15,735; Stefan's build:
LUT4 16,789, ALU 2,536, so the fill is 19,325 of 20,736 (93.2 %, was 97 % that
morning), `cpu_clk` routed 56.39 MHz. iodec's read mux as
a plain OR was dropped: the devices do not hold their read data at 0 when not
selected (the SD card's is new every tick, the timer's, I2C's, extint's and video's
are combinational), so each would need its own gate. Last, the ALU's result as an
AND-OR of shared sources (1,218 -> 1,138; the whole design 15,735 -> 15,596). The
register file's pass-through of W and W2 is not done twice, as first thought:
forwarding covers the instructions 1 and 2 ahead (in execute, in memory access), the
register file the one in writeback and the write at the edge of its read; all are
needed. Its read mux as an AND-OR instead of ?: came out bigger (822 -> 874): kept.
Tried and dropped: `synth_gowin` without
`-nowidelut` (wide muxes into the MUX2_LUT5 .. 8 cells) makes it bigger, 16,264 LUTs
instead of 13,980.

**2026-12-15, the 2-way cache and the prefetch buffer.** Sizes with yosys 0.33 alone
(`synth_gowin -nowidelut`, not the Windows build): the cache 1,035 -> 1,162 LUT
(+127), ALU 231 -> 230, block RAMs 5 -> 5 (with `no_rw_check` on both RAMs: without
it yosys adds a bypass, a register and a mux, for each of the 128 + 27 bits); fetch
440 -> 695 LUT (+255, mostly the IB's 128-bit choice of the line port or the PB) and
ALU 35 -> 68 (the IB + 1 and the line end). About +415 LUT + ALU together, with about
830 free before (19,906 of 20,736): the placer may not find room. A new path: the
early tag word -> one 11-bit compare -> the data RAM's read address (a block RAM's
setup, not the stall network). To be checked on the Windows build: fill, `cpu_clk`.
The Windows build with both did not place: LUT4 17,593 + ALU 2,718 = 20,311 of 20,736
(98 %). So the PB is a parameter, `PREFETCH` (`computer.v` -> `cpu.v` -> `fetch.v`),
0 in `computer.v` for now: fetch is then exactly as before (yosys: the same LUTs and
ALU), and the 2-way cache and the new memory map go in alone. That placed (16:50): LUT4
17,310 + ALU 2,650 = 19,960 of 20,736 (96.3 %; before the 2-way cache 19,906, so it
costs about 54 cells on the real build), BSRAM 40 of 46 (unchanged), DFF 7,438;
`cpu_clk` routed at 56.04 MHz (before 53.77 MHz). Then three queues of the devices
went from LUT RAM into block RAMs (`../computer/README.md`, the sound): LUT4 + ALU
19,556 (94.3 %), RAM16SDP4 85 -> 37, BSRAM 43 of 46; so `PREFETCH` = 1 again in
`computer.v`. That placed (18:00): LUT4 17,075 + ALU 2,726 = 19,801 of 20,736 (95.5 %;
the PB about 245 cells), RAM16SDP4 37, BSRAM 43; `cpu_clk` routed 54.62 MHz.

**2026-12-15, the decoder's control word from a block-RAM ROM: tried, not taken.**
The idea: most opcodes' control word depends on byte 0 and the step alone, so it
could come from a ROM (512 x 74 bits, 3 block RAMs, read at the same edge as the
register file, with the pre-decode's address), with only the opcodes that depend on
bytes 1 .. 3 or f_inject left in logic, to make room for fetch's prefetch buffer. Built
and measured (yosys 0.33, `synth_gowin -nowidelut`, decode with regfile and
sequencer): 2,501 LUT + ALU before, 2,554 with the ROM (+53, and 3 block RAMs);
with the constants' selectors still from logic and only the rest from the ROM, 2,509.
The logic it would remove is cheap (the opcodes the ROM can hold are the simple stack
ops); what costs is the opcodes that look at their other bytes and the constants
(`decoder_k`'s muxes), and with the selectors from a ROM yosys can no longer simplify
those muxes for the combinations that occur. Dropped. Found on the way, and fixed:
`const_of` in `decoder.v` read `p_val` and `l_val` itself in a continuous assign, which
is evaluated again only when its arguments change, so in simulation a constant could
be stale (LDR3's offset, ADD3 with PC); synthesis was right (same size after the fix).

**2026-12-12, a placement that broke the SD card** (`../sdcard/sdcard.v`). The
bitstream of 11:40 (nextpnr PASS, `cpu_clk` 58.00 MHz routed) booted from the card
(the boot loader read it), but FORTH found no card: every byte read from it was 0
(with the card deselected, MISO pulled up, too), and a transfer took some 150 times
as long as its DIV says. The CTRL register read back right. The same sources placed
with `make seeds` (best: seed 3, 58.34 MHz) worked again. Both logs say `Failed to
route net 'clocks.cpu_clk' ... using dedicated routing` (to one sink near the SD
pins), so that warning alone does not tell a bad placement; nextpnr checks setup
only, not hold, so PASS does not guarantee a placement works either. With the chip at
about 85 % the placer moves the card's shifter around from seed to seed. Since then
every pin of the card comes straight from a register or goes straight into one
(SCLK, MOSI, CS registers; MISO into `miso_q`, taken one tick after the falling
edge): in `sdcard_tb` with the card's MISO 30 ns late it still passes, the old
shifter failed (495 errors). After each new bitstream: `SD-INFO` and `512 LIST` at
the prompt before trusting it.

**Earlier** (`timing/core.v`: the five stages with two 8 KB block RAMs, `make timing` in
`timing`; yosys 0.71, nextpnr-himbaechel, three seeds): 54.6 .. 56.8 MHz after the
LISP opcodes and the short result path of execute (49 .. 52 MHz before that, the
same with and without the LISP opcodes). So 42 MHz has about 25 % to spare. The
critical paths, each about 17.5 .. 18.3 ns, two thirds of it routing:

- decode: the instruction from fetch -> the big case of decode -> the register
  file's read address -> the read -> operand B into execute (`fwd.b_val`);
- the stall network: `x_load` / the bus handshake -> `load_use` / `mem_stall` ->
  `advance` -> `go` -> the enables of the registers of stage 3 (the flags);
- execute: a register of stage 3 -> ALU b -> the adder -> the result into
  `x_result`.

For 63 MHz both of the first two must get shorter: a pre-decode (the registers the
operands read worked out a tick early, so decode reads the register file straight
from a register: done, see decode), and `mem_stall` from a register in stage 4
(which costs about a tick per memory access; not done). The stage-3 value `s3` is
picked one-hot (`e_s3h`, an AND-OR) to shorten the third path, and the choice of
`x_result` in forwarding is worked out a tick early (from `e_load`).

After each of these the router found another path of the same length: 52.9 .. 56.2
MHz with the pre-decode and the one-hot `s3`, 53.6 .. 55.4 MHz with the early
`x_result` choice too. About two thirds of each path is routing, across a design of
about 7,000 LUTs: the core sits at about 55 MHz. 63 MHz would take a deeper
pipeline (more stages, with longer branch penalties and more forwarding), not more
small cuts. So the computer runs at 42 MHz, with about 25 % to spare.

**After the opcodes of 2026-11** (WAIT .. the stack limits), `timing/core.v`, yosys
0.71 and nextpnr-himbaechel 0.11 (the YoWASP builds), three seeds, routed:

| seed | before them | with them, first | CLZ / PCNT as trees, `x2_data` from `ya` | and the new ops' flags from their inputs |
|------|-------------|------------------|------------------------------------------|------------------------------------------|
| 1    | 71.6 MHz    | 65.2 MHz         | 74.2 MHz                                 | 78.4 MHz |
| 2    | 72.8 MHz    | 69.4 MHz         | 72.2 MHz                                 | 79.7 MHz |
| 3    | 72.3 MHz    | 70.1 MHz         | 72.4 MHz                                 | 79.4 MHz |

The whole computer (`make board`) with the last version routes at 67.8 MHz for
`cpu_clk` (the pixel clock 81.7 MHz). With the nextpnr of the Windows OSS CAD Suite
the numbers are lower (the core about 50 MHz, the computer 52.4 MHz with the second
column's flags path): compare numbers only from one build.

What it took:
- CLZ and PCNT were first written as loops over the 32 bits, which yosys made chains
  32 deep; now trees, 5 levels.
- The second write (`x2_data`) takes only `ya`: its ALU result is always the adder's
  or a logic op's.
- Z and N came from the ALU's final result `y`, after the choice between all its ops:
  the path from a forwarded operand through the ALU into the flags register, the
  critical one with every seed of the Windows nextpnr (before the new ops too). The
  ALU now builds `y` in two parts, `y_old` (ops 0 .. 31) and `y_new` (CLZ .. MAXU),
  and takes the flags of the new ops from their inputs (`f_new`: CLZ's Z is a[31],
  PCNT's and ABS's Z is a == 0, MIN .. MAXU take Z and N of the operand they pick);
  Z and N of the old ops come from `y_old`. The flags are the same as before.

The stack check was never on the critical path: its comparisons start from registers.

**Earlier** (before ADD3, LDR3 / STR3, MOV2, ENTER / LEAVE, INCR, ST, the LISP
opcodes), measured with yosys 0.71 and nextpnr-himbaechel (Gowin, GW2AR-LV18QN88C8/I7),
`--freq 63`, on the core: fetch, decode, execute, memory access and writeback, with
two 8 KB block RAMs for code and data (no cache, SDRAM or memory bus yet):

| seed | max frequency after routing |
|------|-----------------------------|
| 1    | 68.4 MHz |
| 2    | 67.6 MHz |
| 3    | 72.8 MHz |

So the core passes 63 MHz, with 1 .. 2 ns to spare. (The estimates before routing are
lower, 49 .. 53 MHz: only the routed numbers count.) Used: about 6,500 LUT4 (31 %),
300 ALU, 1,060 DFF, 8 BSRAM, 1 MULT36X36.

The critical path is in execute: from its control registers through forwarding, the
ALU's adder (the carry chain), the flags and conditions, to the second write's data
`x2_data`; about 5 ns logic, 9.6 ns routing. The adders are ripple carry on the
chip's carry chain, which is the fastest form on this FPGA.

With the memory system too (`memsys.v`: bus, block RAM with the code, cache, SDRAM
controller, video port in use; about 6,500 LUT4, 430 ALU, 9 BSRAM):

| seed | forwarding decided in execute | forwarding decided a tick early |
|------|-------------------------------|---------------------------------|
| 1    | 67.1 MHz | 84.9 MHz |
| 2    | 64.4 MHz | 81.6 MHz |
| 3    | 63.0 MHz (fails by a hair) | 77.7 MHz |

With forwarding decided in execute the critical path was there: comparing register
numbers and picking the value (about 4 ns), the ALU's input select, the adder, the
result select. Now that decode works it out a tick early (see Forwarding), the
critical path is from TMPL / the stack pointers through the ALU's adder to
`x2_data`, about 12.9 ns (5.5 logic, 7.4 routing): 63 MHz has 15 .. 35 % to spare.

## Clocks

- The processor and the memory system run on one clock, `cpu_clk`: **42 MHz**
  (`CPU_MHZ` in `../computer/top.v`; 63 MHz with `CPU_MHZ=63`, which does not route yet).
- It comes from the display's PLL, which makes 126 MHz (5 x the 25.2 MHz pixel
  clock, for the HDMI serializer): 126 / 3 on the rPLL's `CLKOUTD3`, or 126 / 2 on
  `CLKOUTD` (`DYN_SDIV_SEL` = 2). Divided in the PLL, not with a flip-flop in the
  logic, so it is a real clock.
- The video unit (`../display/video.v`) already has the processor's clock `cpu_clk`
  apart from its pixel clock, with the handover between them; its SDRAM port is on
  `cpu_clk`.
- The SDRAM at 42 MHz: the inverted clock is enough (`EXT_CLK` = 0, sdram.v), the
  data taken 2 1/2 ticks after the READ (`RD_LAT` 3, `RD_NEG` 1; on the board 2 ticks
  flickered and 3 came a word late: the data is there from about 12 ns after the
  SDRAM's edge until about a tick later). At 63 MHz the same 2 1/2 ticks are 39.7 ns,
  inside that window (about 35.8 .. 47.6 ns; 2 and 3 ticks are outside), so 63 MHz
  would start with the inverted clock too. If the SDRAM read wrong there, `EXT_CLK` = 1
  needs a second 63 MHz clock shifted in
  phase. An rPLL shifts only `CLKOUTP` (at the full frequency), so the cleanest is a
  second rPLL (the GW2A-18 has four) giving 63 MHz on `CLKOUT` (`cpu_clk`) and the
  shifted 63 MHz on `CLKOUTP` (`clk_sdram`). The phase and `RD_LAT` must be found on
  the board.

## Open points

- The LUT reserve, taken 2026-12-12 (for 63 MHz: with the I/O decoder's registers the
  computer had grown to 17,856 LUT4, 86 %, and the Windows nextpnr placed none of six
  seeds). Not as first planned (copies in the register file's block RAM: decode, the
  pre-decode and forwarding would have changed), but inside execute only: the twelve
  slow registers of stage 3 (the eight banked limits, HLIM, VEC, LSPL, LSPH) keep
  their flip-flops for the stack check, CONS's trap and the vectors, and are read from
  a copy in a 16 x 32 distributed RAM (`sh`, 8 RAM16SDP4), written with them. s3's
  AND-OR has 9 inputs instead of 16, and the four bank multiplexers of the limits
  (`lim_s`) are gone. The RAM's read address (`slot`) is a register, set as the
  instruction enters execute, with the bank I xor d_ralt (I changes only with an
  INTR or RTI, both redirects, which throw the entering instruction away); `sh_v`
  gives the reset values of slots not yet written. The computer: 17,856 -> 17,622 LUT4
  (84 %; 155 below the 42 MHz build before 2026-12-12). Tests: `execute_tb`, and a
  version of it that also reads and writes the twelve in both banks (the same writes
  and ticks with the old and the new execute.v), irq_tb, lisp_tb, lith_tb, loop_tb,
  minmax_tb, regfile_tb, computer_tb pass. The rest of the old idea (the busy ones,
  PSP .. TMPH, out of stage 3) stays undone.
- LUT trims outside the processor (2026-12-12, measured with yosys on the module alone):
  the sound's saturation (`../audio/audio.v`, `mix`) read from the sum's top three
  bits instead of two signed 18-bit comparisons per channel: 972 -> 902 LUT+ALU, the
  same output for all 262,144 sums (checked exhaustively); and three tests of the form
  `x >= y - 1` (BCLK's `flip`, the bank's `b_last`, the tone's half period) as
  `x + 1 >= y`, which needs no subtraction of its own: 902 -> 869 (the same for every
  pair of values the first two can have, and for 20 million random pairs and all edges
  of the third). Comparisons with `<`, `>=` become carry chains on this chip: where a
  test of a few bits says the same, it is cheaper.
  The SD card and the SPI flash share one SPI engine (`../sdcard/sdcard.v`, `spi2`):
  each keeps its registers, its received word and its pin registers, the shifter and
  the counters are one. 2 x 158 -> 229 LUT+ALU. An access waits while the other
  device transfers (CTRL reads still answer at once). Tests: sdcard_tb on either
  device at 42 and 63 MHz, a test of the sharing (the other device's access waits, its
  pins rest, each keeps its own word), computer_tb (the boot from the flash, the card,
  an SDSC card, the serial port: the same ticks as before).
  The whole computer by yosys (ABC moves it by about 50 from run to run): 16,498 ->
  16,376 LUT+ALU with the sound's and the SPI changes. (`audio_tb.v` is out of date: it times out in BLEN and the BCLK period,
  with the old audio.v too.)
- Function of R beyond the return stack's top. (L is the allocation pointer of LISP.)
- A garbage collector at VEC + 16 in the operating system (FORTH, `forth/forth.s`,
  VEC = 0 after the boot loader; now THROW -257, "heap full").
- 63 MHz: the clock is there (`CPU_MHZ=63`), but the Windows build routes at 53 .. 58
  MHz (see Timing): it would take execute split in two stages (forward and add in one,
  the flags, the condition, the stack check and the enables in the next), with a tick
  more for a taken jump and one more forwarding source. For now 42 MHz.
- 54 MHz: decided against (2026-12-27), the computer stays at 42 MHz. It would need the
  second rPLL (27 x 2; 126 MHz does not divide to 54), the SD card would get slower (DIV 0
  is 27 MHz, over the card's 25; stretched 13.5 MHz instead of 21), and `cpu_clk` routes at
  53.4 .. 56.8 MHz, so there would be next to nothing to spare. Eight seeds with 54 MHz as
  the target were started and stopped before they had a result.
- `../display`: at 42 and 54 MHz (`make test-clocks`) the video test bench reports 78
  wrong pixels in scrolled.bmp (at 100 MHz none): that picture reads 5 lines past the
  demo pixels, which the processor's random traffic has not written into the SDRAM
  at the slower clocks. The test bench's model, not the video unit; to be fixed there.
- The size of the LISP opcodes, by yosys 0.71
  (synth_gowin, no wide LUTs): execute 2,862 LUTs, 284 ALU, 571 flip-flops (32 of them
  HLIM), 1 MULT36X36; decode 1,896 LUTs, 72 ALU, 130 flip-flops, 32 RAM16SDP4. (By
  yosys 0.33 the LISP opcodes added about 76 LUTs to execute and 57 to decode.) New
  in the critical part of execute:
  the trap (the ALU's borrow) on `redirect` (no longer on the `stackregs` enable or
  `x_store` / `x_wen`: the push is the EXC's); check the routed frequency with `make timing` in `timing`
  (`timing/core.v`: the five stages with two 8 KB block RAMs, as measured above;
  `make test` there runs it first in simulation).
- More exceptions: a misaligned or unmapped address (execute has the address before
  the access), divide by zero (5 .. 7, 14 and 15 are free). A bus error in stage 4
  would come too late to be precise (the instruction has already changed PSP / RSP in
  stage 3). The stack limits (8 .. 13) are done.
- `make timing` with the opcodes of 2026-11: done, see Timing. Near the critical part of execute:
  the stack check (comparators on PSP, RSP, FP and the limits, all from registers, and
  RSP - 4n for ENTER) on `act`, which gates the stores, the register writes and the
  enables of stage 3, and on `redirect`; `wait_hold` on `advance`; the 6-bit ALU op
  and the long ops CLZ, PCNT, ABS, MIN .. MAXU behind `y`. Size by yosys 0.33
  (synth_gowin, no wide LUTs): execute 2,848 -> 3,572 LUTs, 299 -> 553 ALU, 608 -> 782
  flip-flops (128 of them the limits).
- `make timing` with the interrupt logic (new near the critical part: `refuse` on the
  `stackregs` enable and on `x_wen`, the gate of `x_wen` on the forwarded operand).
- TMPL and TMPH are read and written with MOVR, MOV2 and the like; the remainder
  after DIVS is RORC ({C, T} shifted right by one).
  The sequencer is done: ROT and DROT are two steps, all else one.
- The other jumps (CJMPL, CBR, CBRL, UNEXT, NEXT2, NEXT3, RET, RTI, EXEC, INTR and EXC redirect from execute; the calls
  JSRS, JSR, JSRL and the jumps JMPS, JMP, JMPL from decode).
