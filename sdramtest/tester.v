// tester.v: one run over the whole SDRAM: 8 MB of random words written, then read.
//
// Every kilobyte (a row of one bank: 256 words) has its own sequence of random words,
// an xorshift generator started from the run's number and the kilobyte's, so a word
// that went to a wrong address, or is left over from the run before, is wrong too.
//
//   writing   through the cache's port: lines of 4 words
//   reading   through the video unit's port: row bursts of 64 units, 256 words one a
//             tick without a gap, the hardest thing the SDRAM is asked for
//
// ---------------------------------------------------------------- which RD_LAT
// The controller samples at its RD_LAT. If the data is really there a tick earlier, the
// word sampled first is not word 0 but word 1, and so on: the burst comes shifted by
// one. So each word that comes is compared with eight of the sequence at once: column c
// (0 .. 7) compares word n of the burst with word n + 6 - c of the sequence, and counts
// the errors a controller with RD_LAT - 6 + c would have seen. Column 6 is the one it has.
//
// At most one of them is 0; the others count nearly every word (about 200000 hex, 2 M
// words). The words of a burst that a shift moves out of it are not compared.
module tester (
    input  wire         clk,
    input  wire         reset,

    input  wire         start,          // one tick: a run
    input  wire         clear,          // with start: the counts begin at 0
    input  wire [15:0]  run,            // the run's number, never the same twice in a row
    output reg          done,           // one tick: the run is over, the counts are final

    input  wire [2:0]   sel,            // the column bad is of
    output wire [255:0] err,            // wrong words, 32 bits for each column, 0 at the bottom
    output reg  [31:0]  bad,            // 1: this data bit was wrong at least once

    // ../cache/sdram.v: the cache's port (writes) and the video unit's (reads)
    output reg          req,
    output wire         we,
    output wire [22:4]  addr,
    output reg  [127:0] wline,
    input  wire         ack,
    output reg          vreq,
    output wire [22:4]  vaddr,
    output wire [6:0]   vcount,
    input  wire [31:0]  vword,
    input  wire         vvalid,
    input  wire         vack
);
    // ================================================================ random words
    function [31:0] xorshift(input [31:0] a);
        reg [31:0] b, c;
        begin
            b = a ^ (a << 13);
            c = b ^ (b >> 17);
            xorshift = c ^ (c << 5);
        end
    endfunction

    reg  [31:0] x;
    wire [31:0] x_next = xorshift(x);

    // ================================================================ the run
    localparam [3:0] T_IDLE   = 4'd0,
                     T_W_SEED = 4'd1,   // write: a new kilobyte
                     T_W_WARM = 4'd2,   // 8 steps, so that the seeds' likeness is gone
                     T_W_GEN  = 4'd3,   // the 4 words of a line
                     T_W_REQ  = 4'd4,
                     T_W_ACK  = 4'd5,
                     T_R_SEED = 4'd6,   // read: the same
                     T_R_WARM = 4'd7,
                     T_R_LOAD = 4'd8,   // words 0 .. 6 into e[6] .. e[0]
                     T_R_REQ  = 4'd9,
                     T_R_ACK  = 4'd10,
                     T_FLUSH  = 4'd11;  // the last words through the counters

    reg [3:0]  state;
    reg [12:0] kb;                      // the kilobyte: row and bank
    reg [5:0]  unit;                    // the line in it
    reg [2:0]  n;
    reg        kb_last;                 // kb is the last one
    always @(posedge clk) kb_last <= &kb;   // kb stands still long before it is asked

    assign we     = 1'b1;
    assign addr   = {kb, unit};
    assign vaddr  = {kb, 6'd0};
    assign vcount = 7'd64;

    always @(posedge clk) begin
        done <= 1'b0;
        if (reset) begin
            state <= T_IDLE;
            req   <= 1'b0;
            vreq  <= 1'b0;
        end else case (state)
            T_IDLE: begin
                kb   <= 13'd0;
                unit <= 6'd0;
                if (start) state <= T_W_SEED;
            end

            // ---------------------------------------------------- write
            T_W_SEED: begin
                x     <= {3'b100, run, kb};         // never 0
                n     <= 3'd0;
                state <= T_W_WARM;
            end
            T_W_WARM: begin
                x <= x_next;
                n <= n + 1'b1;                      // 7 + 1 = 0
                if (n == 3'd7) state <= T_W_GEN;
            end
            T_W_GEN: begin
                wline <= {x, wline[127:32]};        // the first one ends in bits 31..0
                x     <= x_next;
                n     <= n + 1'b1;
                if (n == 3'd3) state <= T_W_REQ;
            end
            T_W_REQ: begin
                req   <= 1'b1;
                n     <= 3'd0;
                state <= T_W_ACK;
            end
            T_W_ACK:
                if (ack) begin
                    req   <= 1'b0;
                    unit  <= unit + 1'b1;           // 63 + 1 = 0
                    state <= T_W_GEN;
                    if (&unit) begin
                        kb    <= kb + 1'b1;         // the last one + 1 = 0
                        state <= kb_last ? T_R_SEED : T_W_SEED;
                    end
                end

            // ---------------------------------------------------- read
            T_R_SEED: begin
                x     <= {3'b100, run, kb};
                n     <= 3'd0;
                state <= T_R_WARM;
            end
            T_R_WARM: begin
                x <= x_next;
                n <= n + 1'b1;
                if (n == 3'd7) state <= T_R_LOAD;
            end
            T_R_LOAD: begin
                x <= x_next;                        // e moves along, see below
                n <= n + 1'b1;
                if (n == 3'd6) state <= T_R_REQ;
            end
            T_R_REQ: begin
                vreq  <= 1'b1;
                state <= T_R_ACK;
            end
            T_R_ACK: begin
                if (vvalid) x <= x_next;
                if (vack) begin                     // with the last word
                    vreq  <= 1'b0;
                    n     <= 3'd0;
                    kb    <= kb + 1'b1;
                    state <= kb_last ? T_FLUSH : T_R_SEED;
                end
            end

            T_FLUSH: begin
                n <= n + 1'b1;
                if (n == 3'd7) begin
                    done  <= 1'b1;
                    state <= T_IDLE;
                end
            end
            default: state <= T_IDLE;
        endcase
    end

    // ================================================================ the comparison
    // In steps of a tick each: the words' difference, is it 0 (two ticks), count.
    wire move = (state == T_R_LOAD) | vvalid;
    reg  [7:0] word;                                // the word's number in the burst
    always @(posedge clk)
        if (state == T_R_REQ) word <= 8'd0;
        else if (vvalid)      word <= word + 1'b1;

    wire [255:0] e;                                 // the words expected next, by column
    wire [255:0] d;                                 // the differences
    wire [7:0]   v;                                 // ... that count
    genvar c;
    generate
        for (c = 0; c < 8; c = c + 1) begin : column
            reg [31:0] ee, dd;
            reg        vv, w, h;
            reg [3:0]  any;                         // a byte at a time
            reg [31:0] count;
            wire       in_burst;                    // word + 6 - c is 0 .. 255
            if (c < 6)       assign in_burst = (word < 250 + c);
            else if (c == 6) assign in_burst = 1'b1;
            else             assign in_burst = (word != 8'd0);

            assign e[32*c +: 32] = ee;
            assign d[32*c +: 32] = dd;
            assign v[c]          = vv;
            assign err[32*c +: 32] = count;

            if (c == 0) begin : first
                always @(posedge clk) if (move) ee <= x;
            end else begin : next
                always @(posedge clk) if (move) ee <= e[32*(c-1) +: 32];
            end
            always @(posedge clk) begin
                dd  <= vword ^ ee;
                vv  <= vvalid & in_burst;
                any <= {|dd[31:24], |dd[23:16], |dd[15:8], |dd[7:0]};
                w   <= vv;
                h   <= w & (|any);
                if (start & clear) count <= 32'd0;
                else               count <= count + h;
            end
        end
    endgenerate

    // the bits that were wrong, of the column asked for
    reg [31:0] ds;
    reg        vs;
    always @(posedge clk) begin
        ds <= d[32*sel +: 32];
        vs <= v[sel];
        if (start & clear) bad <= 32'd0;
        else if (vs)       bad <= bad | ds;
    end
endmodule
