// bram.v: the block RAM mapped into the address space of the flo32 processor.
//
//   2^BITS bytes (4 KB by default), 64 bits wide: a line (16 bytes) is read in two
//   ticks, its low half (bytes 0..7) first, then its high half (bytes 8..15), so the
//   fetch stage still gets a whole line in one access and can run a program from it,
//   e.g. the first code after reset (the boot loader).
//
// Why 64 bits: a block RAM of the GW2AR is at most 36 bits wide, so a 128-bit line
// takes 4 of them side by side whatever the depth. 64 bits wide, 4 KB is 2 block
// RAMs (512 x 32 each, with byte enables). Until 2026-12-13 it was 128 bits wide and
// 8 KB (4 block RAMs, ready 1 tick after sel); the boot loader uses less than 4 KB.
//
// The same handshake as the cache: sel, we, be, addr and wdata are held until ready
// is 1. ready comes 2 ticks after sel, for reads and writes alike; rline is valid in
// that tick. be has one bit for each byte of the line, bit k for the byte at offset
// k (bits 8k+7..8k). A write touches one half only (stage 4 writes a word): the half
// with an enable in be[15:8] is the high one, else the low one.
//
//   tick 0 (sel)   the memory reads the low half (or writes the word's half)
//   tick 1         the low half is out: kept in lo; the memory reads the high half
//   tick 2 (ready) rline = {the high half, lo}
//
// INIT, if not empty, is a $readmemh file loaded with the FPGA: one 64-bit half line
// per row, as 16 hex digits, line n's low half in row 2n, its high half in row 2n+1
// (the Makefile makes it from the linker's 16-byte lines).

module bram #(
    parameter BITS = 12,               // 2^BITS bytes
    parameter INIT = ""
) (
    input  wire              clk,
    input  wire              reset,
    input  wire              sel,
    input  wire              we,
    input  wire [15:0]       be,
    input  wire [BITS-1:4]   addr,     // the line
    input  wire [127:0]      wdata,
    output wire [127:0]      rline,
    output reg               ready
);
    localparam HALVES = 1 << (BITS - 3);

    reg [63:0] ram [0:HALVES-1];

    integer i;
    initial begin
        // The zero fill is for simulation only: in yosys, a loop that writes the
        // memory before $readmemh in the same initial block throws the file's
        // contents away (the block RAM came up empty on the board). yosys defines
        // SYNTHESIS; rows the file does not give are 0 on the chip anyway.
`ifndef SYNTHESIS
        for (i = 0; i < HALVES; i = i + 1) ram[i] = 64'h0;
`endif
        if (INIT != "") $readmemh(INIT, ram);
    end

    // the tick of the access: 0 the first (sel), 1 the second
    reg second;
    always @(posedge clk)
        if (reset)              second <= 1'b0;
        else if (sel & ~ready)  second <= ~second;

    // ready in the third tick (after sel and the second), for one tick
    always @(posedge clk)
        if (reset) ready <= 1'b0;
        else       ready <= sel & ~ready & second;

    // the half: the high one in the second tick; in the first the low one, or the
    // one a write goes to
    wire        high_w = |be[15:8];
    wire        half   = second | (we & high_w);
    wire [7:0]  hbe    = high_w ? be[15:8] : be[7:0];
    wire [63:0] hdata  = high_w ? wdata[127:64] : wdata[63:0];
    wire        write  = sel & ~ready & ~second & we;

    reg [63:0] rd;      // the memory's output
    reg [63:0] lo;      // the low half, kept
    always @(posedge clk) begin
        if (write)
            for (i = 0; i < 8; i = i + 1)
                if (hbe[i]) ram[{addr, half}][8*i +: 8] <= hdata[8*i +: 8];
        rd <= ram[{addr, half}];
        if (second) lo <= rd;
    end

    assign rline = {rd, lo};
endmodule
