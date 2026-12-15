// membus.v: the memory bus of the flo32 processor.
//
//   Two masters: stage 4 (memory access, 32-bit words) and stage 1 (fetch, 16-byte
//   lines). Stage 4 has priority over stage 1.
//   Three slaves, picked by the address: the SDRAM (through the cache), the mapped
//   block RAM (bram.v, inside this module) and the I/O range.
//
// ---------------------------------------------------------------- the address map
//   0x0000_0000 - 0x007F_FFFF   SDRAM, 8 MB, through the cache
//   BRAM_BASE   + 2^BRAM_BITS   block RAM (default 0xF000_0000 - 0xF000_0FFF, 4 KB)
//   0xFFFF_0000 - 0xFFFF_FFFF   I/O, 64 KB (io_addr = bits 15..0)
//   anything else               nothing: reads 0, writes are ignored, done in 2 ticks
//
// ---------------------------------------------------------------- the masters
// Both use the cache's handshake: the master sets its sel and the rest and holds them
// until its ready is 1; that tick ends the access, and the data read is valid in it.
//
//   stage 4: d_sel, d_we, d_be (4 bits), d_addr, d_wdata  ->  d_rdata, d_ready
//   stage 1: line_sel, line_addr[31:4] (reads only)       ->  line_data, line_ready
//
// When both ask in the same tick, stage 4 gets the bus. An access that has started is
// never broken off: if stage 1 already has the bus, stage 4 waits until its line is
// in, then goes first.
//
// ---------------------------------------------------------------- the slaves
// The cache and the block RAM answer with a whole line, rline: the cache gives the line
// it holds (its cpu_rline), the block RAM puts its line together from two halves.
// Stage 4 takes its word out of the line with d_addr[3:2]. The I/O answers with one
// word, io_rdata, which goes to stage 4 only (2026-12-15, to save LUTs: before, the
// 128-bit line was a mux of the cache, the block RAM, the I/O word 4 times and 0).
// So stage 1 gets the block RAM's line or else the cache's: a fetch from the I/O range
// or from nothing gets the cache's line of that moment, not the I/O word or 0 (no
// program runs code from there). Stage 4 reads as before, nothing included (0).
//
//   cache:  c_sel, c_we, c_be, c_addr[22:0], c_wdata   ->  c_rline, c_ready
//   I/O:    io_sel, io_we, io_be, io_addr[15:0], io_wdata  ->  io_rdata, io_ready
//
// A slave sees the same handshake: its inputs are held from sel until its ready.
//
// ---------------------------------------------------------------- timing
// d_ready ends stage 4's access and so the processor's stall: it is on the
// processor's critical path. No slave answers in the first tick of an access (the
// cache 1 tick after sel at the earliest, the block RAM 2 ticks after it, the I/O through its
// register), so the answer is only taken from the second tick on, when owner is set:
// then owner says whose access it is, and slave (a register, the address decode of
// the tick before, the same address) which slave answers. The master multiplexer and
// the address decode are off the ready's path. An address where nothing is answers in
// the second tick (it was the first).

module membus #(
    parameter [31:0] BRAM_BASE = 32'hF000_0000,   // aligned to 2^BRAM_BITS
    parameter        BRAM_BITS = 12,              // 4 KB
    parameter        BRAM_INIT = ""
) (
    input  wire         clk,
    input  wire         reset,          // synchronous, active high

    // master: stage 4, memory access
    input  wire         d_sel,
    input  wire         d_we,
    input  wire [3:0]   d_be,
    input  wire [31:0]  d_addr,
    input  wire [31:0]  d_wdata,
    output wire [31:0]  d_rdata,
    output wire         d_ready,

    // master: stage 1, fetch
    input  wire         line_sel,
    input  wire [31:4]  line_addr,
    output wire [127:0] line_data,
    output wire         line_ready,

    // what comes next (for the cache's early tag): stage 3's load or store, and the
    // line fetch will most likely read next (its PC's, or the line after it: the
    // prefetch, ../stage1/fetch.v)
    input  wire         d_next,
    input  wire [31:0]  d_next_addr,
    input  wire [31:4]  f_next_addr,

    // slave: the cache
    output wire         c_sel,
    output wire         c_we,
    output wire [3:0]   c_be,
    output wire [22:0]  c_addr,
    output wire [31:0]  c_wdata,
    input  wire [127:0] c_rline,
    input  wire         c_ready,
    output wire [22:4]  c_hint,         // the line of the access that comes next (a guess)

    // slave: the I/O
    output wire         io_sel,
    output wire         io_we,
    output wire [3:0]   io_be,
    output wire [15:0]  io_addr,
    output wire [31:0]  io_wdata,
    input  wire [31:0]  io_rdata,
    input  wire         io_ready
);
    // ================================================================ who has the bus
    // owner: the master whose access is going on (NONE between accesses). grant: who
    // has it in this tick: the owner, or, when there is none, stage 4 before stage 1.
    localparam [1:0] NONE = 2'd0, DATA = 2'd1, FETCH = 2'd2;

    reg  [1:0] owner;
    wire [1:0] grant = (owner != NONE) ? owner :
                       d_sel           ? DATA  :
                       line_sel        ? FETCH : NONE;

    // the bus: what the master with the grant asks for
    wire         b_sel   = (grant != NONE);
    wire         b_we    = (grant == DATA) & d_we;
    wire [31:0]  b_addr  = (grant == DATA) ? d_addr : {line_addr, 4'b0000};
    wire [3:0]   b_be    = d_be;
    wire [31:0]  b_wdata = d_wdata;

    // the guess for the cache (see ../../cache/cache.v, timing): whose access starts
    // next, in the bus's order (stage 4 before fetch). A master that asks and does not
    // have the bus is next; else stage 3's load or store (x_addr at the next edge);
    // else fetch, waiting or about to ask for its next line (its PC's, or the one it
    // prefetches). Only for the tag RAM's
    // read address: a wrong guess costs 2 ticks, nothing more.
    wire        d_wait = d_sel & (owner != DATA);
    wire        f_wait = line_sel & (owner != FETCH);
    assign c_hint = d_wait ? d_addr[22:4] :
                    d_next ? d_next_addr[22:4] :
                    f_wait ? line_addr[22:4] : f_next_addr[22:4];

    // ================================================================ which slave
    wire to_sdram = (b_addr[31:23] == 9'd0);
    wire to_bram  = (b_addr[31:BRAM_BITS] == BRAM_BASE[31:BRAM_BITS]);
    wire to_io    = (b_addr[31:16] == 16'hFFFF);

    // the cache
    assign c_sel   = b_sel & to_sdram;
    assign c_we    = b_we;
    assign c_be    = b_be;
    assign c_addr  = b_addr[22:0];
    assign c_wdata = b_wdata;

    // the block RAM: the word goes in its place in the line
    wire         m_sel = b_sel & to_bram;
    wire [127:0] m_rline;
    wire         m_ready;
    bram #(.BITS(BRAM_BITS), .INIT(BRAM_INIT)) block_ram (
        .clk(clk), .reset(reset),
        .sel(m_sel), .we(b_we), .be({12'h000, b_be} << {b_addr[3:2], 2'b00}),
        .addr(b_addr[BRAM_BITS-1:4]), .wdata({4{b_wdata}}),
        .rline(m_rline), .ready(m_ready)
    );

    // the I/O
    assign io_sel   = b_sel & to_io;
    assign io_we    = b_we;
    assign io_be    = b_be;
    assign io_addr  = b_addr[15:0];
    assign io_wdata = b_wdata;

    // ================================================================ the answer
    // from the second tick of an access on (see timing): owner and slave are registers
    localparam [1:0] SL_NONE = 2'd0, SL_SDRAM = 2'd1, SL_BRAM = 2'd2, SL_IO = 2'd3;
    reg [1:0] slave;
    always @(posedge clk)
        slave <= to_sdram ? SL_SDRAM : to_bram ? SL_BRAM : to_io ? SL_IO : SL_NONE;

    wire started = (owner != NONE);
    wire b_ready = started & ((slave == SL_SDRAM) ? c_ready :
                              (slave == SL_BRAM)  ? m_ready :
                              (slave == SL_IO)    ? io_ready : 1'b1);
    wire [127:0] b_rline = (slave == SL_BRAM) ? m_rline : c_rline;    // stage 1: a line
    wire [31:0]  b_word  = b_rline[{d_addr[3:2], 5'b00000} +: 32];

    assign d_ready    = (owner == DATA)  & b_ready;
    assign line_ready = (owner == FETCH) & b_ready;
    assign d_rdata    = (slave == SL_IO)   ? io_rdata :
                        (slave == SL_NONE) ? 32'h0    : b_word;
    assign line_data  = b_rline;

    // the owner keeps the bus until its ready
    always @(posedge clk)
        if (reset)        owner <= NONE;
        else if (b_ready) owner <= NONE;
        else              owner <= grant;
endmodule
