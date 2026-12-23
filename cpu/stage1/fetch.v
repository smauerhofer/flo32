// fetch.v: stage 1 of the flo32 pipeline, the fetch stage.
//
//   It reads whole 16-byte lines into its line store (4 lines) and hands
//   the decode stage one instruction per tick, as long as the instructions come from
//   the PC's line.
//
// ---------------------------------------------------------------- instructions
// An instruction is 1 to 4 bytes long, little-endian like the memory: the byte at the
// PC is the first byte, in bits 7..0 of f_instr. The top 2 bits of the first byte
// give the length:
//
//   first byte bits 7..6   00 = 1 byte, 01 = 2 bytes, 10 = 3 bytes, 11 = 4 bytes
//
// so the fetch stage knows the PC of the next instruction in the same tick, with no
// decoding at all.
//
// ---------------------------------------------------------------- the line boundary
// f_instr is the 4 bytes from PC[3:0] on, from the PC's line; a byte that would come
// from beyond the end of the line (offset 16 and up) is 0, whatever the memory holds
// there. The next PC is PC + length, but never past the start of the next line (pc.v):
// an instruction that runs over the end of its line is executed with its missing bytes
// taken as 0, and the next instruction is the one at the start of the next line. The
// missing bytes are nowhere in memory. (2026-12-23; before, the next instruction
// started after them, so they had to be there, as 0s.)
//
// So an instruction whose last bytes are 0 may be cut off at the end of a line; any
// other one that does not fit needs padding in front of it (SKIP).
//
// ---------------------------------------------------------------- the line store
// (2026-12-17; before: one line, the IB, and the line after it, the PB, in registers)
// Fetch keeps 16 lines (256 bytes; LB = 4, 2^LB lines; until 2026-12-20 4), direct mapped:
// a line goes into slot line[7:4] (address bits 7..4), so 16 lines in a row always have
// slots of their own. The data, the tags (address bits 31..8) are in LUT RAM (RAM16SDP4: one write port, reads without a
// clock), the valid bits in registers. The PC's line is read where it is: nothing
// moves between buffers, and fetch hands decode an instruction whenever the PC's line
// is there (hit), after a step into the next line or a jump as well.
//
// While the PC's line is there and the line port is free, fetch reads the next line
// (PC's + 1) into its slot unless it is there already (the prefetch; not from the
// I/O range). When the PC's line is not there, fetch reads it (a demand fill) into its
// slot. A fill that has started is always finished (the handshake does not allow
// giving up), even after a redirect: its line is kept.
//
// So a loop of up to 16 lines with the words it calls (if they do not share slots), a call and the return into the caller's line, and a
// jump into the next line read nothing once their lines are in: a taken jump costs
// only the redirect. (Measured before, in FORTH with the performance counters: a
// taken jump cost about 7 ticks, 5 of them reading the line again, often after a
// prefetch that had to finish first. fetch_tb.v phase 3, a loop of 5 instructions
// over 2 lines: 23.5 ticks a round before, 6.0 now, no line read.) Size (yosys 0.33,
// fetch alone): 638 LUT, 148 DFF, 53 RAM16SDP4; before 746 LUT, 457 DFF.
//
// PREFETCH = 0 leaves the prefetch out (demand fills only). next_line is the line
// fetch will most likely ask for next: the PC's + 1 while the PC's line is there,
// else the PC's. The memory bus uses it as its guess for the cache's early tag
// (../stage4/membus.v, f_next_addr).
//
// ---------------------------------------------------------------- stores into code
// snoop_we, snoop_line: a store in stage 4 (cpu.v), from its first tick there, before the
// memory has it: it goes to the bus before any line fetch asks for after it. The slot holding that line drops it, and a fill of
// that line going on (or ending now) is not used: the next fetch from the line reads
// it again. So code the program writes (the FORTH compiler, DOES>, the boot loader
// loading the system) is always fetched as written, however long a slot keeps its
// line. Stores of other bus masters (the blitter) are not seen: they must not write
// code. (A test bench without stores into code ties snoop_we to 0.)
//
// ---------------------------------------------------------------- the decode stage
// f_valid, f_pc, f_instr and f_len are registers. When stall is 0 the decode stage
// takes them at the next rising edge (if f_valid). When stall is 1 they are held.
// f_len is the length by the opcode, also when the instruction is cut off by the line's
// end: decode works out the next instruction's address by the same rule (decoder.v, next).
// f_instr always holds 4 bytes: those after f_len belong to the next instruction
// (or are 0 past the end of the line); the decode stage must ignore them.
//
// redirect (a taken branch, a jump, an interrupt, ...) comes from a later stage. At
// the next edge the PC becomes redirect_pc and f_valid becomes 0: the instruction in
// f_* is thrown away, even if stall is 1.
//
// f_next_instr and f_load tell decode what f_instr will be after the next edge, so it
// can work out the registers its operands read a tick early (decode.v, the pre-decode).
//
// ---------------------------------------------------------------- the line port
// The same handshake as the cache: fetch sets line_sel and line_addr and holds them
// until line_ready is 1. That tick ends the access, and line_data is valid during it.
// line_data is the line little-endian: the byte at offset k in bits 8k+7..8k (the
// same layout as the cache's data_ram).
//
// A fill that has started is always finished, even after a redirect (the handshake
// does not allow giving up halfway); then, if the PC has moved on, the next fill starts.
//
// ---------------------------------------------------------------- UNEXT, predicted
// (2026-12-16) An UNEXT (0x48, byte 1 bits 7..4 = 0) is taken as a jump here, in fetch:
// as it goes into f_*, the PC becomes its target in the same line, {PC[31:4], byte 1
// bits 3..0}, instead of PC + 2, and f_pred = 1 goes with it. So a loop that goes on
// costs no tick (before: 2, the redirect from execute). Execute checks it: when R is 0
// the loop ends, and execute redirects to the instruction after the UNEXT (decode puts
// that address into d_imm for a predicted UNEXT): the end of the loop costs the 2 ticks
// a taken branch costs. The target is in the PC's line, so it is a hit. PREDICT = 0
// leaves it out (fetch as before, f_pred always 0).
//
// ---------------------------------------------------------------- SKIP
// (2026-12-16) SKIP (0x3C, 1 byte) ends the line: as it goes into f_*, the PC becomes
// the start of the next line, {PC[31:4] + 1, 4'h0}, instead of PC + 1. The rest of the
// line is not fetched. It steps into the next line like any instruction at the end of
// a line (no gap when the line store holds it). SKIP itself goes on to decode, where
// it is a NOP: it costs 1 tick, where padding with NOPs costs one tick per byte (up to
// 15). It is not a redirect: nothing already fetched is thrown away.
//
// ---------------------------------------------------------------- interrupts, exceptions
// Stage 1 takes an interrupt or an exception by handing decode one instruction that is
// not in memory (irq_sequence.v), with f_inject = 1 and f_pc = the PC. The PC does not
// move: it is the address of the first instruction not fetched, where the program goes
// on after the handler's RTI / RET. Everything older is already in the pipeline and
// finishes; nothing younger has been fetched. So the interrupt is precise.
//
//   - an exception: a redirect with redirect_exc = 1 (decode, an undefined opcode) moves
//     the PC to the instruction that failed and asks for EXC redirect_exc_n there. The
//     next instruction into f_* is that EXC, with f_pc = the failing instruction.
//   - an interrupt: while irq_pending is 1 (a device asks, and the I flag is 1; cpu.v
//     puts the two together), the next instruction into f_* is INTR irq_num.
//
// An exception goes before an interrupt. After the injected instruction stage 1 fetches
// nothing more and waits for a redirect: INTR and EXC always jump (to the vector, or
// for an INTR that execute turns down, back to f_pc). A redirect from an instruction
// older than the injected one throws it away; if the interrupt is still pending it is
// injected again, at the new PC. An instruction waiting in f_* (stall) goes first.
//
// ---------------------------------------------------------------- RET
// (PREDRET = 1, 2026-12-20) A RET jumps to R, and R is the top of the return stack in the
// register file. When no instruction still in the pipeline writes R (r_free, cpu.v), it
// has the value the RET will find in execute: then fetch jumps there itself as the RET
// goes into f_*, with f_pred = 1, and execute does not jump again. Nothing is guessed, so
// nothing has to be checked or repaired. The RET costs no tick then, instead of 2. When R
// is still on its way (right after a call, a RET, >R ...), it goes as before: execute
// jumps. The pop of R and the stack check are as before; a RET that fails the check is
// run again after the handler, as it was (execute redirects to it).
//
// ---------------------------------------------------------------- the PC
// The PC (pc.v) is the address of the next instruction to fetch. reset sets it to
// RESET_PC, 0xF000_0000 by default: the mapped block RAM, which holds the boot code
// when the FPGA is loaded (the SDRAM is empty at power-up). It is an output
// too, so the rest of the processor (and a test bench) can see it.
//
// Timing: a hit gives one instruction per tick. A miss costs 1 tick to start the fill,
// the memory's latency, and 1 tick to use the line. Going on into the next line, or
// jumping into any line held, costs nothing more (see the line store).

module fetch #(
    parameter [31:0] RESET_PC = 32'hF000_0000,    // the mapped block RAM: boot from it
    parameter        PREFETCH = 1,                // the prefetch of the next line: 0 = left out
    parameter        PREDICT  = 1,                // UNEXT taken in fetch: 0 = left out
    parameter        LB       = 4,                // the line store: 2^LB lines (2 .. 4)
    parameter        PREDRET  = 0                 // RET taken in fetch (r_free, r): 1 in cpu.v
) (
    input  wire         clk,
    input  wire         reset,          // synchronous, active high

    // from a later stage
    input  wire         redirect,
    input  wire [31:0]  redirect_pc,
    input  wire         redirect_exc,   // with redirect: inject EXC redirect_exc_n at redirect_pc
    input  wire [7:0]   redirect_exc_n,
    input  wire         irq_pending,    // an interrupt is pending (and enabled): take it
    input  wire [7:0]   irq_num,        // its number: INTR irq_num

    // a store in stage 4: the slot holding its line drops it (see above)
    input  wire         snoop_we,
    input  wire [31:4]  snoop_line,

    // R, for a RET (see above): r is the register file's R, the write of this tick passed
    // through; r_free = 1: no instruction in decode, execute or memory access writes R
    input  wire         r_free,
    input  wire [31:0]  r,

    // to stage 2, decode
    input  wire         stall,          // decode cannot take f_* at the next edge
    output reg          f_valid,
    output reg  [31:0]  f_pc,
    output reg  [31:0]  f_instr,
    output reg  [2:0]   f_len,          // 1..4
    output reg          f_inject,       // from the interrupt sequence, not from memory
    output reg          f_pred,         // an UNEXT or RET whose jump fetch has taken (see above)
    output wire [31:0]  f_next_instr,   // what f_instr becomes at the next edge ...
    output wire         f_load,         // ... if f_load (for decode's pre-decode)

    // the line port: to the cache
    output reg          line_sel,
    output reg  [31:4]  line_addr,
    input  wire [127:0] line_data,
    input  wire         line_ready,
    output wire [31:4]  next_line,      // the line it will most likely ask for next

    // the program counter
    output wire [31:0]  pc
);
    // ================================================================ the line store
    // 2^LB slots of one line each, direct mapped: a line goes into slot line[LB+3:4], so
    // 2^LB lines in a row always have slots of their own, and the next line never
    // takes the slot of the line the PC is in. The data in LUT RAM (RAM16SDP4: one
    // write port, read without a clock), the tags (the address bits above) too, the
    // valid bits in registers; nothing moves between buffers: the PC's line is read
    // where it is. A RAM16SDP4 is 16 deep, so 16 lines take no more of them than 4.
    localparam LN = 1 << LB;
    localparam TL = LB + 4;             // the tag: address bits 31 .. TL
    (* ram_style = "distributed" *)
    reg [127:0]  lines [0:LN-1];
    (* ram_style = "distributed" *)
    reg [31:TL]  tags  [0:LN-1];
    reg [LN-1:0] valid;
    reg         line_bad;               // a store hit the fill's line meanwhile: not used

    wire [31:4] pc_line = pc[31:4];
    wire [31:4] ib_next = pc_line + 1'b1;                       // the line after the PC's
    wire [LB-1:0]  s_pc    = pc_line[TL-1:4];
    wire [LB-1:0]  s_nx    = ib_next[TL-1:4];
    wire [127:0] ib_data = lines[s_pc];
    wire        hit     = valid[s_pc] & (tags[s_pc] == pc_line[31:TL]);
    wire        nx_hit  = valid[s_nx] & (tags[s_nx] == ib_next[31:TL]);
    wire        io_next = (ib_next[31:16] == 16'hFFFF);  // no prefetch from the I/O range
    assign      next_line = (PREFETCH != 0 && hit) ? ib_next : pc_line;

    // the 4 bytes from the PC on, 0 past the end of the line
    wire [159:0] padded = {32'h0, ib_data};
    wire [31:0]  window = padded[{pc[3:0], 3'b000} +: 32];
    wire [2:0]   len    = {1'b0, window[7:6]} + 3'd1;
    wire [4:0]   pc_end = {1'b0, pc[3:0]} + {2'b00, len};   // bit 4: the next PC is past the line

    // f_* can be loaded when decode takes what is there, or when it is empty
    wire        take   = !stall | !f_valid;

    wire        step_out;                // (below: the PC steps past its line now)
    wire        fill_done = line_sel & line_ready;
    wire [LB-1:0]  s_fill    = line_addr[TL-1:4];
    wire        snoop_fill = snoop_we & (line_addr == snoop_line);   // a store into the line filled
    wire [LB-1:0]  s_snoop   = snoop_line[TL-1:4];
    wire        snoop_hit = snoop_we & (tags[s_snoop] == snoop_line[31:TL]);

    always @(posedge clk)
        if (fill_done) begin
            lines[s_fill] <= line_data;
            tags[s_fill]  <= line_addr[31:TL];
        end

    // ================================================================ the fills
    always @(posedge clk) begin
        if (reset) begin
            valid    <= {LN{1'b0}};
            line_sel <= 1'b0;
            line_bad <= 1'b0;
        end else begin
            // a store into a line held here drops it; a fill of that line going on
            // (or ending now) is not used
            if (snoop_hit)
                valid[s_snoop] <= 1'b0;
            if (fill_done)
                valid[s_fill] <= !line_bad & !snoop_fill;

            // ---- the line port
            if (line_sel) begin
                if (line_ready) begin
                    line_sel <= 1'b0;
                    line_bad <= 1'b0;
                end else if (snoop_fill)
                    line_bad <= 1'b1;
            end else if (!redirect) begin
                if (!hit) begin                            // the PC's line: a demand fill
                    line_sel  <= 1'b1;
                    line_addr <= pc_line;
                end else if (PREFETCH != 0 && !nx_hit & !io_next) begin
                    line_sel  <= 1'b1;                     // prefetch the next line
                    line_addr <= ib_next;
                end
            end
        end
    end

    // ================================================================ interrupts, exceptions
    // irq_busy: an INTR or EXC has gone into f_*; until the next redirect nothing more
    // comes. exc_req, exc_n: an exception asked for by the last redirect.
    reg         irq_busy;
    reg         exc_req;
    reg  [7:0]  exc_n;

    wire        inject  = (exc_req | irq_pending) & !irq_busy;    // f_* gets INTR / EXC

    wire [31:0] seq_instr;
    irq_sequence irq_seq (
        .exc(exc_req), .num(exc_req ? exc_n : irq_num), .instr(seq_instr)
    );

    // an instruction from memory goes into f_*
    wire        from_mem = hit & !inject & !irq_busy;

    // an UNEXT going into f_*: the PC goes to its target in the line (it stays in the line)
    wire        unext    = (PREDICT != 0) & (window[7:0] == 8'h48) & (window[15:12] == 4'h0);
    wire        pred_go  = take & from_mem & unext;
    wire [31:0] pred_pc  = {pc[31:4], window[11:8]};

    // a RET going into f_*: the PC goes to R, if R is what it will be when the RET is in
    // execute (r_free), and not in the upper half of the addresses: a RET that is thrown
    // away later (behind a jump) may find anything in R, and a line read from the I/O
    // range could take something from a device
    wire        ret      = (PREDRET != 0) & (window[7:0] == 8'h01) & r_free & !r[31];
    wire        ret_go   = take & from_mem & ret;

    // a SKIP going into f_*: the PC goes to the start of the next line
    wire        skip     = (window[7:0] == 8'h3C);
    wire        skip_go  = take & from_mem & skip;
    wire [31:0] skip_pc  = {ib_next, 4'h0};

    assign      step_out = take & from_mem & (pc_end[4] | skip) & !unext & !ret;

    // ================================================================ the PC
    // It moves on when an instruction from memory goes into f_*; a redirect wins, and
    // it stays while an interrupt is pending or being taken.
    pc #(.RESET_PC(RESET_PC)) program_counter (
        .clk(clk), .reset(reset),
        .load(redirect | pred_go | skip_go | ret_go),
        .load_value(redirect ? redirect_pc : ret ? r : skip ? skip_pc : pred_pc),
        .irq_pending(inject | irq_busy),
        .step(take & from_mem), .len(len),
        .value(pc)
    );

    // ================================================================ f_*
    // for decode's pre-decode: the instruction that goes into f_* at the next edge
    assign f_next_instr = inject ? seq_instr : window;
    assign f_load       = !reset & !redirect & take & (inject | from_mem);

    always @(posedge clk) begin
        if (reset | redirect) begin
            f_valid  <= 1'b0;
            irq_busy <= 1'b0;
            exc_req  <= !reset & redirect_exc;
            exc_n    <= redirect_exc_n;
        end else if (take) begin
            if (inject) begin
                f_valid   <= 1'b1;
                f_pc      <= pc;
                f_instr   <= seq_instr;
                f_len     <= 3'd2;
                f_inject  <= 1'b1;
                f_pred    <= 1'b0;
                irq_busy  <= 1'b1;
                exc_req   <= 1'b0;
            end else begin
                f_valid <= from_mem;
                if (from_mem) begin
                    f_pc     <= pc;
                    f_instr  <= window;
                    f_len    <= len;
                    f_inject <= 1'b0;
                    f_pred   <= unext | ret;
                end
            end
        end
    end
endmodule
