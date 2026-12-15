// blitter.v: the blitter of the flo32 computer. It fills and copies rectangles of
// bytes in the screen's region of the SDRAM, by itself, while the processor goes on.
//
//   FILL      every byte of the rectangle from COLOUR (a 32-bit pattern, see below)
//   COPY      the rectangle at SRC to DST (from and to any bytes)
//   COPY-KEY  the same, but a byte 0 of SRC is not written: it is transparent (as a
//             sprite's pixel 0)
//
// Every address is in the screen's region, 0x780000 - 0x7FFFFF (512 KB): the text,
// the pixels, and 148 KB free for programs (tiles, pictures off the screen, a
// screen saved). Only the low 19 bits of SRC and DST count: 0x790000 and 0x10000 are
// the same address. The region is write-through and never read from the cache
// (../cache/cache.v), so what the blitter writes is what the processor reads next.
//
// A rectangle is HEIGHT rows of WIDTH bytes; row r of DST starts at DST + r DSTRIDE,
// of SRC at SRC + r SSTRIDE. For the pixels: WIDTH the pixels across, HEIGHT the
// lines, DSTRIDE 640 (a picture in the spare memory may be as wide as it is: SSTRIDE
// its width). For the text (a cell is 4 bytes): WIDTH 4 times the cells, strides
// 320. SRC, DST and WIDTH may be any bytes.
//
// It always goes forwards: the rows top down, each row left to right. So a COPY
// whose DST overlaps its SRC is right when DST is below SRC (DST < SRC: scrolling up,
// or left). When DST is above SRC and they overlap (scrolling down, or right), the
// program copies in pieces that do not overlap: a row at a time from the last row
// up, and a row that overlaps itself through a buffer elsewhere (the FORTH word BLIT
// does that: ../forth/editor.fs). Going backwards in hardware would cost more LUTs
// than the chip has left (2026-12-13).
//
// ---------------------------------------------------------------- the registers
//   0xFFFF_0D00 + 4 * io_addr[4:2], 32-bit stores (io_be does not count):
//     0  SRC      bits 18..0: the source's top left byte (COPY, COPY-KEY)
//     1  DST      bits 18..0: the destination's top left byte
//     2  SIZE     bits 9..0 WIDTH, bytes (0: nothing); bits 25..16 HEIGHT, rows (0:
//                 nothing)
//     3  STRIDE   bits 15..0 SSTRIDE, bits 31..16 DSTRIDE: bytes from a row to the next
//     4  COLOUR   FILL: byte k of each aligned word of DST gets byte k of COLOUR. For
//                 one colour c of the pixels: c * $01010101; for text cells: the cell
//     5  CMD      write: starts the blitter (and clears DONE). bits 1..0 the operation:
//                 0 FILL, 1 COPY, 2 COPY-KEY (3 the same); bit 2 IE: DONE interrupts
//     6  ACK      write: clears DONE
//   A read of any of them gives STATUS: bit 0 BUSY (it is working), bit 1 DONE (it
//   has finished since DONE was cleared), bit 2 IE, bit 3 always 1 (the blitter is
//   there: a computer built without it, BLIT = 0, reads 0).
//   While BUSY, writes to 0 .. 5 are ignored: wait until it is done (or its interrupt).
//   After reset: all 0, not busy.
//
//   The interrupt: line 5 of the interrupt controller (vector 21), irq = DONE & IE.
//   The handler writes ACK, then EOI.
//
// ---------------------------------------------------------------- how it works
// It goes through the destination a row at a time, and each row a unit of 16 bytes
// (aligned to 16) at a time: the chunk. For a COPY it reads the two source units
// from the one with the source of the chunk's first word on (one burst of 2, or two
// of 1 when they cross a kilobyte) into a shift register of 8 words, shifts it on
// to that word (0 .. 3 ticks), then writes the chunk in one burst of 4 words, the
// register shifting a word a tick. Each word written is put together from the
// register's first two words (the funnel, shifted by (SRC - DST) mod 4 bytes, in two
// steps of 2 to 1). The bytes of the chunk outside the rectangle (and the keyed
// ones) are masked (the SDRAM's DQM): nothing around the rectangle is read or
// written back. No RAM: the register is flip-flops, which the chip has to spare (its
// LUTs are scarce: 2026-12-13 it did not place, 2026-12-15 it does, after the ALU
// was made smaller).
//
// Before it starts it lets the cache write its pending line of the region out (the
// write-combining buffer, flush/wc_pending), so it reads what the processor wrote.
// While it works, the processor must not write the bytes it works on (it may write
// anything else of the region, and read anything).
//
// Its bursts go after the processor's (../cache/sdram.v): the processor waits at most
// one of them, about 20 ticks. Speed at 42 MHz, roughly: FILL 16 bytes in about 9
// ticks, 75 MB/s (the whole 640 x 480 screen in about 4 ms); COPY 16 bytes in about
// 25 ticks, 27 MB/s (a 16 x 16 tile in about 15 us, the whole screen in about 12 ms).
//
// The cache's handshake, as the other devices: io_sel and the rest held until
// io_ready; io_ready is a register, so an access takes two ticks; a write takes
// effect in the first.

module blitter #(
    parameter [3:0] REGION = 4'hF      // byte address bits 22..19: 0x780000 - 0x7FFFFF
) (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    // ---- the processor (iodec.v)
    input  wire        io_sel,
    input  wire        io_we,
    input  wire [4:2]  io_addr,
    input  wire [31:0] io_wdata,
    output wire [31:0] io_rdata,
    output reg         io_ready,
    output wire        irq,            // line 5 of the interrupt controller

    // ---- the cache: its pending line of the region out first
    output wire        flush,
    input  wire        wc_pending,

    // ---- the SDRAM controller (../cache/sdram.v, its blitter port)
    output wire        breq,
    output wire        bwe,
    output wire [22:4] baddr,
    output wire [1:0]  bcount,         // a read: 1 or 2 units (a write: always 1)
    input  wire [31:0] bword,          // a word read (with bvalid)
    input  wire        bvalid,
    input  wire        back,
    input  wire        bwtake,
    input  wire [1:0]  bwi,
    output wire [31:0] bwdata,
    output wire [3:0]  bwbe
);
    // ================================================================ the registers
    reg [18:0] src, dst;
    reg [9:0]  width, height;
    reg [9:0]  wm1;                    // WIDTH - 1 (worked out when SIZE is written)
    reg [15:0] sstride, dstride;
    reg [31:0] colour;
    reg [1:0]  op;                     // 0 FILL, 1 COPY, 2 / 3 COPY-KEY
    reg        ie, done;

    wire copy = (op != 2'd0);
    wire key  = op[1];

    // ================================================================ the machine
    localparam [3:0] B_IDLE  = 4'd0,
                     B_SYNC  = 4'd1,   // the cache's pending line out
                     B_ROW   = 4'd2,   // a row: its ends
                     B_CHUNK = 4'd3,   // a chunk: its masks, its source
                     B_READ  = 4'd4,   // the two source units into the register
                     B_ALIGN = 4'd5,   // the register on to the chunk's first word
                     B_WRITE = 4'd6,   // the chunk's write burst
                     B_NEXT  = 4'd7,   // the next chunk, or the next row
                     B_FIN   = 4'd8;

    reg [3:0]  state;
    wire       busy = (state != B_IDLE);

    assign io_rdata = {28'h0, 1'b1, ie, done, busy};
    assign irq      = done & ie;
    assign flush    = (state == B_SYNC);

    // ---- the rows
    reg [18:0] drow, srow;             // the row's first byte, destination and source
    reg [9:0]  rows;                   // the rows still to do, this one included
    reg [18:0] delta;                  // SRC - DST of this row (mod 2^19)
    reg [18:4] hi_u;                   // the row's last byte: its unit
    reg [3:0]  lo4, hi4;               // the row's first and last byte in their units
    reg        first;                  // the chunk is the row's first
    reg [18:4] unit;                   // the chunk: its unit

    // ---- the adders on the DSPs (2026-12-15): three ALU54Ds, without a clock (blit_add54
    // below). Two independent 19-bit sums share one 54-bit adder: they lie side by side
    // with a 0 bit between them, which catches the low sum's carry (it never reaches the
    // high one). So the LUTs keep only the registers and their muxes.
    //   rowstep  the next row:  drow + DSTRIDE, srow + SSTRIDE
    //   ends     the row's last byte, drow + WIDTH - 1, and the source of the chunk's
    //            first byte, {unit, 0000} + delta
    //   diff     delta = srow - drow (a subtracter)
    wire [38:0] rowstep, ends;
    wire [18:0] diff;
    blit_add54 #(.W(39)) add_rows (
        .a({srow, 1'b0, drow}), .b({3'b000, sstride, 1'b0, 3'b000, dstride}), .q(rowstep));
    blit_add54 #(.W(39)) add_ends (
        .a({unit, 4'b0000, 1'b0, drow}), .b({delta, 1'b0, 9'h000, wm1}), .q(ends));
    blit_add54 #(.W(19), .SUB(1)) sub_delta (.a(srow), .b(drow), .q(diff));

    wire [18:0] row_hi = ends[18:0];                // the row's last byte
    wire        last   = (unit == hi_u);            // the chunk is the row's last
    wire [3:0]  c_lo   = first ? lo4 : 4'd0;        // the chunk's bytes: c_lo .. c_hi
    wire [3:0]  c_hi   = last  ? hi4 : 4'd15;
    wire [18:0] sa     = ends[38:20];               // the source of its first byte

    reg  [1:0]  lo_w, hi_w;            // its first and last word written
    reg  [3:0]  lo_m, hi_m;            // the bytes of those two words
    reg  [18:4] rd_u;                  // B_READ: the next source unit to read
    reg  [1:0]  rd_n;                  //   ... units still to read (2, 1)
    reg  [1:0]  skip;                  // B_ALIGN: shifts still to do

    // a read burst stays in its kilobyte: one unit when it is the last one there
    wire [1:0]  rd_cnt = (rd_u[9:4] == 6'd63) ? 2'd1 : rd_n;

    // ================================================================ the register
    // 8 words: in at the top (sr[7]) while reading, out at the bottom (sr[0]) while
    // aligning and writing. It shifts in one of those ticks, never else.
    reg  [31:0] sr [0:7];
    wire        shift = (state == B_READ) ? bvalid :
                        (state == B_ALIGN) ? (skip != 0) :
                        (state == B_WRITE) & bwtake;
    integer k;
    always @(posedge clk)
        if (shift) begin
            for (k = 0; k < 7; k = k + 1)
                sr[k] <= sr[k + 1];
            sr[7] <= bword;
        end

    // the funnel: the 4 bytes from byte s on of {sr[1], sr[0]}, s = (SRC - DST) mod 4:
    // two steps of 2 to 1, by 2 bytes (s bit 1), then by 1 byte (s bit 0)
    wire [63:0] pair = {sr[1], sr[0]};
    wire [39:0] half = delta[1] ? pair[55:16] : pair[39:0];
    wire [31:0] word = delta[0] ? half[39:8]  : half[31:0];

    // ---- the word bwi of the write burst, and its bytes
    wire [1:0]  wb   = bwi;
    wire [3:0]  in_m = (wb < lo_w || wb > hi_w) ? 4'b0000 :
                       ((wb == lo_w) ? lo_m : 4'b1111) & ((wb == hi_w) ? hi_m : 4'b1111);
    wire [3:0]  nz   = {|word[31:24], |word[23:16], |word[15:8], |word[7:0]};

    assign bwdata = copy ? word : colour;
    assign bwbe   = key ? (in_m & nz) : in_m;

    // ---- the SDRAM's requests
    assign breq   = (state == B_READ) | (state == B_WRITE);
    assign bwe    = (state == B_WRITE);
    assign baddr  = {REGION, (state == B_WRITE) ? unit : rd_u};
    assign bcount = rd_cnt;

    // ================================================================ the processor's side
    wire we    = io_sel & io_we & !io_ready;          // once, in the first tick
    wire we_ok = we & !busy;
    wire start = we_ok & (io_addr == 3'd5);

    always @(posedge clk)
        if (reset) io_ready <= 1'b0;
        else       io_ready <= io_sel & !io_ready;

    always @(posedge clk)
        if (reset) begin
            src <= 0; dst <= 0; width <= 0; height <= 0; wm1 <= 0;
            sstride <= 0; dstride <= 0; colour <= 0;
            op <= 2'd0; ie <= 1'b0; done <= 1'b0;
        end else begin
            if (we_ok) case (io_addr)
                3'd0: src     <= io_wdata[18:0];
                3'd1: dst     <= io_wdata[18:0];
                3'd2: begin width <= io_wdata[9:0]; height <= io_wdata[25:16];
                            wm1 <= io_wdata[9:0] - 10'd1; end
                3'd3: begin sstride <= io_wdata[15:0]; dstride <= io_wdata[31:16]; end
                3'd4: colour  <= io_wdata;
                3'd5: begin op <= io_wdata[1:0]; ie <= io_wdata[2]; end
                default: ;
            endcase
            // DONE: set at the end (that wins over an ACK in the same tick), cleared
            // by a start or an ACK
            if (state == B_FIN)
                done <= 1'b1;
            else if (start | (we & (io_addr == 3'd6)))
                done <= 1'b0;
        end

    // ================================================================ the work
    // drow, srow, unit and delta are cleared at reset: they meet in the packed adders, and
    // in simulation an unknown one would make the other sum unknown too (free: the
    // flip-flops' own reset)
    always @(posedge clk)
        if (reset) begin
            state <= B_IDLE;
            drow <= 0; srow <= 0; unit <= 0; delta <= 0;
        end else case (state)
        B_IDLE:
            if (start) begin
                drow  <= dst;
                srow  <= src;
                rows  <= height;
                state <= (width == 0 || height == 0) ? B_FIN : B_SYNC;
            end
        B_SYNC:
            if (!wc_pending)
                state <= B_ROW;
        B_ROW: begin
            delta <= diff;
            lo4   <= drow[3:0];
            hi_u  <= row_hi[18:4];
            hi4   <= row_hi[3:0];
            unit  <= drow[18:4];
            first <= 1'b1;
            state <= B_CHUNK;
        end
        B_CHUNK: begin
            lo_w  <= c_lo[3:2];
            hi_w  <= c_hi[3:2];
            lo_m  <= 4'b1111 << c_lo[1:0];
            hi_m  <= 4'b1111 >> (~c_hi[1:0]);
            rd_u  <= sa[18:4];
            rd_n  <= 2'd2;
            skip  <= sa[3:2];
            state <= copy ? B_READ : B_WRITE;
        end
        B_READ:
            if (back) begin
                rd_u <= rd_u + rd_cnt;
                rd_n <= rd_n - rd_cnt;
                if (rd_n == rd_cnt)
                    state <= B_ALIGN;
            end
        B_ALIGN:
            if (skip != 0)
                skip <= skip - 1'b1;
            else
                state <= B_WRITE;
        B_WRITE:
            if (back)
                state <= B_NEXT;
        B_NEXT:
            if (!last) begin
                unit  <= unit + 1'b1;
                first <= 1'b0;
                state <= B_CHUNK;
            end else if (rows == 10'd1)
                state <= B_FIN;
            else begin
                rows  <= rows - 1'b1;
                drow  <= rowstep[18:0];
                srow  <= rowstep[38:20];
                state <= B_ROW;
            end
        B_FIN:
            state <= B_IDLE;
        default:
            state <= B_IDLE;
        endcase
endmodule

// blit_add54: q = a + b, or a - b (SUB = 1), W bits (at most 54), in one DSP macro's
// ALU54D without a clock: mode 2 (A +/- B + CASI, CASI = 0), every register bypassed.
// As perf_add54 in ../cpu/perf.v and timer_add54 in ../timer/timer.v (those with the
// output register), each named for its file.
//   Synthesis (yosys defines SYNTHESIS): the ALU54D; with FLO32_NODSP defined (yosys
//   -D FLO32_NODSP) the same in LUTs instead. Simulation: always the LUT version.
module blit_add54 #(
    parameter W   = 39,
    parameter SUB = 0
) (
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    output wire [W-1:0] q
);
`ifdef SYNTHESIS
`ifndef FLO32_NODSP
`define BLIT_ADD54_DSP
`endif
`endif
`ifdef BLIT_ADD54_DSP
    wire [53:0] dout;
    ALU54D #(
        .AREG(1'b0), .BREG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0),
        .ACCLOAD_REG(1'b0), .OUT_REG(1'b0), .B_ADD_SUB(SUB ? 1'b1 : 1'b0), .C_ADD_SUB(1'b0),
        .ALUD_MODE(2), .ALU_RESET_MODE("SYNC")
    ) dsp (
        .A({{(54-W){1'b0}}, a}), .B({{(54-W){1'b0}}, b}), .ASIGN(1'b0), .BSIGN(1'b0),
        .ACCLOAD(1'b0), .CASI(55'h0), .CLK(1'b0), .CE(1'b1), .RESET(1'b0),
        .DOUT(dout), .CASO()
    );
    assign q = dout[W-1:0];
`else
    assign q = SUB ? a - b : a + b;
`endif
endmodule
