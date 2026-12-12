// regfile_tb.v: tests regfile.v (r0 .. r31 in block RAM, since 2026-12-12).
//
//   make test-regfile
// or by hand:
//   iverilog -g2005 -o regfile_tb.vvp regfile_tb.v regfile.v
//   vvp regfile_tb.vvp
//
// The read selectors are as decode gives them: a_sel / b_sel the selector of this
// tick (a register), a_nsel / b_nsel the one they take at the next edge (the block
// RAM's read address). The test bench picks a_nsel / b_nsel at random every tick,
// often the register written now or a tick ago (the passing through at the edge of
// the read, and in the tick of the write), sometimes the same as now (decode holds).
// Writes to any register on W and to T, S, R, L on W2, at random, both at once too;
// now and then reset. Every tick both ports and T, S, R, L are compared with a model:
// the registers as written, with the value being written in this tick passed through
// (W before W2), a special selector that is not in this file reading 0.

`timescale 1ns/1ps
module regfile_tb;
    reg clk = 0;
    always #18.5 clk = ~clk;              // 27 MHz

    // the selectors of the special registers
    localparam [5:0] T = 6'b100000, S = 6'b100001, R = 6'b100010, L = 6'b100011;

    reg         reset = 1;
    reg  [5:0]  a_sel = 0, b_sel = 0, a_nsel = 0, b_nsel = 0, w_sel = 0;
    reg         w_en = 0;
    reg  [31:0] w_data = 0;
    reg         w2_en = 0;
    reg  [1:0]  w2_sel = 0;
    reg  [31:0] w2_data = 0;
    wire [31:0] a_data, b_data, t, s, r, l;

    regfile dut (
        .clk(clk), .reset(reset),
        .a_sel(a_sel), .a_nsel(a_nsel), .a_data(a_data),
        .b_sel(b_sel), .b_nsel(b_nsel), .b_data(b_data),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data),
        .t(t), .s(s), .r(r), .l(l)
    );

    // ---- the model: 0..31 the register file, 32..35 T, S, R, L (block RAM starts at 0)
    reg [31:0] m [0:35];
    integer errors = 0, i, n;
    integer seed = 11;
    reg [5:0] last_w = 0;

    // 0..31 the register file, 32..35 T, S, R, L, 36: a special selector that is not
    // in the register file (bits 4..2 not 000: in stage 3); it reads as 0
    function integer index(input [5:0] sel);
        index = !sel[5] ? sel[4:0] : (sel[4:2] == 3'b000) ? 32 + sel[1:0] : 36;
    endfunction

    function [31:0] model_read(input [5:0] sel);
        model_read = index(sel) == 36                         ? 32'h0   :
                     (w_en  && index(sel) == index(w_sel))   ? w_data  :
                     (w2_en && index(sel) == 32 + w2_sel)    ? w2_data : m[index(sel)];
    endfunction

    task expect(input [31:0] got, input [31:0] want, input [8*16-1:0] what);
        begin
            if (got !== want) begin
                errors = errors + 1;
                if (errors <= 20) $display("%t %0s: %h, expected %h (a_sel %h b_sel %h w %b %h w2 %b %0d)",
                                           $realtime, what, got, want, a_sel, b_sel, w_en, w_sel, w2_en, w2_sel);
            end
        end
    endtask

    // a selector to read: often a register written just now or a tick ago
    function [5:0] pick(input integer rnd);
        case (rnd & 7)
            0, 1:    pick = w_sel;
            2:       pick = last_w;
            3:       pick = {1'b1, 3'b000, rnd[5:4]};             // T, S, R, L
            4:       pick = {1'b1, rnd[6:2]};                      // any special one
            default: pick = {1'b0, rnd[8:4]};                      // r0 .. r31
        endcase
    endfunction

    initial begin
        for (i = 0; i < 36; i = i + 1) m[i] = 0;
        @(posedge clk); #1; reset = 0;
        for (n = 0; n < 200000; n = n + 1) begin
            // the inputs of this tick (just after an edge)
            w_en    = $random(seed);
            w_sel   = $random(seed) & 1 ? {1'b0, $random(seed)} : {1'b1, 3'b000, $random(seed)};
            if (($random(seed) & 15) == 0) w_sel = {1'b1, $random(seed)};   // not here: ignored
            w_data  = $random(seed);
            w2_en   = ($random(seed) & 3) == 0;
            w2_sel  = $random(seed);
            w2_data = $random(seed);
            reset   = ($random(seed) & 1023) == 0;
            a_nsel  = (($random(seed) & 3) == 0) ? a_sel : pick($random(seed));
            b_nsel  = (($random(seed) & 3) == 0) ? b_sel : pick($random(seed));
            #5;
            expect(a_data, model_read(a_sel), "port A");
            expect(b_data, model_read(b_sel), "port B");
            if (!reset) begin
                expect(t, model_read(T), "T");
                expect(s, model_read(S), "S");
                expect(r, model_read(R), "R");
                expect(l, model_read(L), "L");
            end
            // the edge: the model writes as the file does (W2 first, then W: W wins)
            @(posedge clk);
            if (w2_en)                                        m[32 + w2_sel] = w2_data;
            if (w_en && index(w_sel) != 36)                   m[index(w_sel)] = w_data;
            if (reset) for (i = 32; i < 36; i = i + 1)        m[i] = 0;
            last_w = w_sel;
            a_sel = a_nsel; b_sel = b_nsel;
            #1;
        end
        $display("%0d ticks", n);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
