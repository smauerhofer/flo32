// fifo.v: a queue of bytes for the serial port, first in, first out.
//
//   The queue from chapter 21 of the book, with three changes:
//
//   - Its size is a parameter: 2^BITS bytes, all of them usable. A counter of
//     BITS+1 bits says how many wait, so full and empty look different without
//     keeping one place free.
//   - The first byte is shown at once (head), not one tick later: the memory is
//     small enough for the chip's LUT RAM, which is read without a clock. take in
//     the same tick removes it.
//   - full is an output: the transmitter's queue must make the processor wait
//     instead of losing the byte.
//   - BLOCK = 1 (2026-12-15) puts the bytes into a block RAM instead of LUT RAM (LUT
//     RAM takes most of a logic block's LUTs for every 16 x 4 bits). A block RAM is
//     read with a clock: it reads, at every edge, the place the first byte will be at
//     after the edge (out + take), and a byte written at that edge into that place
//     comes through a bypass register. head is then the same as with LUT RAM.
//
//   put while full is ignored (the byte is lost: the receiver's queue counts that
//   as an overrun), unless take comes in the same tick: a byte leaves and the new
//   one takes its place. take while empty is ignored.

module fifo #(
    parameter BITS  = 4,                    // 2^BITS bytes
    parameter BLOCK = 0                     // 1: in a block RAM (see above)
) (
    input  wire          clk,
    input  wire          reset,             // synchronous, active high: empties it
    input  wire          put,
    input  wire [7:0]    data,
    input  wire          take,
    output wire [7:0]    head,              // the first byte, when ready
    output wire          ready,             // 1: at least one byte waits
    output wire          full,              // 1: no more room
    output reg  [BITS:0] used               // how many bytes wait
);
    localparam SIZE = 1 << BITS;

    reg [BITS-1:0] in, out;

    assign ready = (used != 0);
    assign full  = (used == SIZE);

    wire do_take = take & ready;
    wire do_put  = put & (~full | do_take);

    generate if (BLOCK) begin : g_block
        // the place of the first byte after this edge, read at this edge; what the
        // RAM gives when it is also written at this edge is not used (no_rw_check)
        (* ram_style = "block", no_rw_check *)
        reg [7:0]      bytes [0:SIZE-1];
        reg [7:0]      q, byp_d;
        reg            byp;
        wire [BITS-1:0] out_n = reset ? {BITS{1'b0}} : out + do_take;
        always @(posedge clk) begin
            if (do_put)
                bytes[in] <= data;
            q     <= bytes[out_n];
            byp   <= do_put & (in == out_n);
            byp_d <= data;
        end
        assign head = byp ? byp_d : q;
    end else begin : g_lut
        reg [7:0]      bytes [0:SIZE-1];
        always @(posedge clk)
            if (do_put)
                bytes[in] <= data;
        assign head = bytes[out];
    end endgenerate

    always @(posedge clk) begin
        if (reset) begin
            in   <= 0;
            out  <= 0;
            used <= 0;
        end else begin
            if (do_put)  in  <= in + 1'b1;
            if (do_take) out <= out + 1'b1;
            used <= used + do_put - do_take;
        end
    end
endmodule
