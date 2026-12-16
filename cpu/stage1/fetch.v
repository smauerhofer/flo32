// fetch.v: stage 1 of the flo32 pipeline, the fetch stage.
//
//   It reads whole 16-byte lines into a 16-byte instruction buffer (IB) and hands
//   the decode stage one instruction per tick, as long as the instructions come from
//   the line in the buffer.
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
// The IB holds one line, PC[31:4]. f_instr is the 4 bytes from PC[3:0] on; a byte
// that would come from beyond the end of the line (offset 16 and up) is 0, whatever
// the memory holds there. The next PC is still PC + length, so an instruction that
// runs over the end of a line is executed with its last bytes taken as 0, and the
// next instruction starts after them, in the next line.
//
// The assembler must make that harmless: an instruction may only cross the end of a
// line if the bytes it puts into the next line are 0 (else pad with NOPs first).
//
// ---------------------------------------------------------------- the prefetch buffer
// (2026-12-15) A second line buffer, the PB, holds the line after the IB's: while the
// PC is in the IB's line and the line port is free, fetch reads IB + 1 into the PB
// (line_pf = 1 for that fill). When the PC steps over the end of the IB's line, the
// IB takes the PB's line at that very edge, so straight-line code runs on without a
// gap (with no PB yet it takes it a tick later, or fills as before). The PB holds no
// line of the I/O range (no read there that the program did not ask for) and nothing
// after a redirect: a redirect empties it, and a prefetch going on at the time is
// finished (the handshake does not allow giving up) and thrown away. So, as before, a
// jump or a call to new code reads it again (unless it is in the IB's own line).
// A demand fill (the PC in neither buffer) empties the PB too.
// PREFETCH = 0 leaves it out: fetch is then as before (one line, the IB), and
// next_line is the PC's line.
//
// next_line is the line fetch will most likely ask for next: the IB's + 1 while the
// PC is in the IB, else the PC's. The memory bus uses it as its guess for the cache's
// early tag (../stage4/membus.v, f_next_addr).
//
// ---------------------------------------------------------------- the decode stage
// f_valid, f_pc, f_instr and f_len are registers. When stall is 0 the decode stage
// takes them at the next rising edge (if f_valid). When stall is 1 they are held.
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
// a taken branch costs. The target is in the IB's line, so it is a hit. PREDICT = 0
// leaves it out (fetch as before, f_pred always 0).
//
// ---------------------------------------------------------------- SKIP
// (2026-12-16) SKIP (0x3C, 1 byte) ends the line: as it goes into f_*, the PC becomes
// the start of the next line, {PC[31:4] + 1, 4'h0}, instead of PC + 1. The rest of the
// line is not fetched. It counts as stepping out of the line, so the IB takes the PB's
// line at that edge (no gap when the PB holds it). SKIP itself goes on to decode, where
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
// ---------------------------------------------------------------- the PC
// The PC (pc.v) is the address of the next instruction to fetch. reset sets it to
// RESET_PC, 0xF000_0000 by default: the mapped block RAM, which holds the boot code
// when the FPGA is loaded (the SDRAM is empty at power-up). It is an output
// too, so the rest of the processor (and a test bench) can see it.
//
// Timing: a hit gives one instruction per tick. A miss costs 1 tick to start the fill,
// the memory's latency, and 1 tick to use the line. Going on into the next line costs
// nothing if the PB holds it (see the prefetch buffer).

module fetch #(
    parameter [31:0] RESET_PC = 32'hF000_0000,    // the mapped block RAM: boot from it
    parameter        PREFETCH = 1,                // the prefetch buffer: 0 = left out (the
                                                  // PB never fills, so synthesis drops it)
    parameter        PREDICT  = 1                 // UNEXT taken in fetch: 0 = left out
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

    // to stage 2, decode
    input  wire         stall,          // decode cannot take f_* at the next edge
    output reg          f_valid,
    output reg  [31:0]  f_pc,
    output reg  [31:0]  f_instr,
    output reg  [2:0]   f_len,          // 1..4
    output reg          f_inject,       // from the interrupt sequence, not from memory
    output reg          f_pred,         // an UNEXT whose jump fetch has taken (see above)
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
    // ================================================================ the IB, the PB
    reg [127:0] ib_data;
    reg [31:4]  ib_tag;
    reg         ib_valid;
    reg [127:0] pb_data;                // the prefetch buffer: the line ib_tag + 1
    reg [31:4]  pb_tag;
    reg         pb_valid;
    reg         line_pf;                // the fill going on is a prefetch (into the PB)
    reg         pf_kill;                // ... and a redirect came: throw it away

    wire        hit    = ib_valid & (ib_tag == pc[31:4]);
    wire        pb_hit = pb_valid & (pb_tag == pc[31:4]);
    wire [31:4] ib_next = ib_tag + 1'b1;
    wire        io_next = (ib_next[31:16] == 16'hFFFF);  // no prefetch from the I/O range
    assign      next_line = (PREFETCH != 0 && hit) ? ib_next : pc[31:4];

    // the 4 bytes from the PC on, 0 past the end of the line
    wire [159:0] padded = {32'h0, ib_data};
    wire [31:0]  window = padded[{pc[3:0], 3'b000} +: 32];
    wire [2:0]   len    = {1'b0, window[7:6]} + 3'd1;
    wire [4:0]   pc_end = {1'b0, pc[3:0]} + {2'b00, len};   // bit 4: the next PC is past the line

    // f_* can be loaded when decode takes what is there, or when it is empty
    wire        take   = !stall | !f_valid;

    // the IB takes the PB's line: at the edge where the PC steps into it, or later
    wire        step_out;                // (below: the PC steps past the IB's line now)
    wire        swap   = !redirect & ((step_out & pb_valid) | (!hit & pb_hit));

    // ================================================================ the fills
    always @(posedge clk) begin
        if (reset) begin
            ib_valid <= 1'b0;
            pb_valid <= 1'b0;
            line_sel <= 1'b0;
            line_pf  <= 1'b0;
            pf_kill  <= 1'b0;
        end else begin
            // ---- the buffers
            if (line_sel & line_ready & !line_pf) begin   // a demand fill: into the IB
                ib_data  <= line_data;
                ib_tag   <= line_addr;
                ib_valid <= 1'b1;
                pb_valid <= 1'b0;
            end else if (swap) begin
                ib_data  <= pb_data;
                ib_tag   <= pb_tag;
                pb_valid <= 1'b0;
            end
            if (line_sel & line_ready & line_pf & !pf_kill & !redirect) begin
                pb_data  <= line_data;                    // a prefetch: into the PB
                pb_tag   <= line_addr;
                pb_valid <= 1'b1;
            end
            if (redirect)
                pb_valid <= 1'b0;

            // ---- the line port
            if (line_sel) begin
                if (line_ready)
                    line_sel <= 1'b0;
                if (redirect & line_pf)
                    pf_kill  <= 1'b1;
            end else if (!redirect) begin
                if (!hit & !pb_hit) begin                 // the PC's line: a demand fill
                    line_sel  <= 1'b1;
                    line_pf   <= 1'b0;
                    pf_kill   <= 1'b0;
                    line_addr <= pc[31:4];
                end else if (PREFETCH != 0 && hit & !pb_valid & !io_next) begin   // prefetch
                    line_sel  <= 1'b1;
                    line_pf   <= 1'b1;
                    pf_kill   <= 1'b0;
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

    // an UNEXT going into f_*: the PC goes to its target in the line (it stays in the IB)
    wire        unext    = (PREDICT != 0) & (window[7:0] == 8'h48) & (window[15:12] == 4'h0);
    wire        pred_go  = take & from_mem & unext;
    wire [31:0] pred_pc  = {pc[31:4], window[11:8]};

    // a SKIP going into f_*: the PC goes to the start of the next line
    wire        skip     = (window[7:0] == 8'h3C);
    wire        skip_go  = take & from_mem & skip;
    wire [31:0] skip_pc  = {ib_next, 4'h0};

    assign      step_out = take & from_mem & (pc_end[4] | skip) & !unext;

    // ================================================================ the PC
    // It moves on when an instruction from memory goes into f_*; a redirect wins, and
    // it stays while an interrupt is pending or being taken.
    pc #(.RESET_PC(RESET_PC)) program_counter (
        .clk(clk), .reset(reset),
        .load(redirect | pred_go | skip_go),
        .load_value(redirect ? redirect_pc : skip_go ? skip_pc : pred_pc),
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
                    f_pred   <= unext;
                end
            end
        end
    end
endmodule
