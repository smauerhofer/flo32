// extint_tb.v: tests extint.v, the four interrupt inputs: CTRL's bits (EN, LEVEL, POL,
// FILTER): the edges (falling, rising), the levels (low, high), the clear by a 1 in
// FLAGS, EN and irq, PINS, and the filter
// (DEBOUNCE 4 here: a sample every 16 ticks, so a bounce shorter than that counts for
// nothing).
//
//   make test
// or by hand:
//   iverilog -g2005 -s extint_tb -o extint_tb.vvp extint_tb.v extint.v
//   vvp extint_tb.vvp

`timescale 1ns / 1ps

module extint_tb;
    reg         clk = 1'b0, reset = 1'b1;
    reg         io_sel = 1'b0, io_we = 1'b0;
    reg  [3:0]  io_be = 4'hF;
    reg  [4:2]  io_addr = 3'd0;
    reg  [31:0] io_wdata = 32'h0;
    wire [31:0] io_rdata;
    wire        io_ready;
    reg  [3:0]  pins = 4'hF;
    wire [3:0]  irq;

    extint #(.DEBOUNCE(4)) dut (
        .clk(clk), .reset(reset),
        .io_sel(io_sel), .io_we(io_we), .io_be(io_be), .io_addr(io_addr),
        .io_wdata(io_wdata), .io_rdata(io_rdata), .io_ready(io_ready),
        .pins(pins), .irq(irq)
    );

    always #12 clk = ~clk;

    localparam PINS = 3'd0, FLAGS = 3'd1, CTRL = 3'd2;
    // CTRL's bits per input: EN, LEVEL, POL, FILTER
    localparam EN = 1, LEVEL = 2, POL = 4, FILTER = 8;
    integer errors = 0;
    reg [31:0] rd;

    task access(input we, input [2:0] a, input [31:0] d);
        begin
            @(negedge clk); io_sel = 1'b1; io_we = we; io_addr = a; io_wdata = d;
            @(posedge clk); while (!io_ready) @(posedge clk);
            #1 rd = io_rdata;
            @(negedge clk); io_sel = 1'b0; io_we = 1'b0;
        end
    endtask
    task write(input [2:0] a, input [31:0] d); access(1'b1, a, d); endtask
    task read(input [2:0] a); access(1'b0, a, 32'h0); endtask
    task check(input [31:0] got, input [31:0] want, input [8*40-1:0] what);
        if (got !== want) begin
            errors = errors + 1;
            $display("FAIL: %0s: %h, expected %h", what, got, want);
        end
    endtask
    task ticks(input integer n); repeat (n) @(posedge clk); endtask

    initial begin
        ticks(4); @(negedge clk) reset = 1'b0; ticks(4);

        read(PINS);  check(rd, 32'hF, "PINS idle high");
        read(FLAGS); check(rd, 32'h0, "no flags after reset");
        check(irq, 4'h0, "no irq after reset");

        // ---- input 0, a falling edge (CTRL 0): F without EN, no irq
        pins[0] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h1, "F0 on a fall");
        check(irq, 4'h0, "no irq: EN 0");
        read(PINS);  check(rd, 32'hE, "PINS input 0 low");
        write(CTRL, EN);
        check(irq, 4'h1, "irq 0 with EN");
        write(FLAGS, 32'h1); read(FLAGS); check(rd, 32'h0, "F0 cleared");
        check(irq, 4'h0, "irq 0 after the clear");
        pins[0] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h0, "no F0 on a rise (falling edge)");

        // ---- input 1 a rising edge, input 2 low, input 3 high; all with EN
        write(CTRL, 32'h7351);      // 3: EN LEVEL POL, 2: EN LEVEL, 1: EN POL, 0: EN
        read(CTRL);  check(rd, 32'h7351, "CTRL reads back");
        // input 3 is high now (idle): its level is there at once
        ticks(3);
        read(FLAGS); check(rd, 32'h8, "F3 while high");
        check(irq, 4'h8, "irq 3 while high");
        write(FLAGS, 32'h8);
        read(FLAGS); check(rd, 32'h8, "F3 stays while high");
        pins[3] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h0, "F3 gone when low");

        pins[1] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h0, "no F1 on a fall (rising edge)");
        pins[1] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h2, "F1 on a rise");
        check(irq, 4'h2, "irq 1");
        write(FLAGS, 32'h2);

        pins[2] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h4, "F2 while low");
        write(FLAGS, 32'h4);
        read(FLAGS); check(rd, 32'h4, "F2 stays while low");
        pins[2] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h0, "F2 gone when high");
        pins[3] = 1'b1;

        // ---- EN off: the flag still comes, no irq
        write(CTRL, POL << 4);                         // input 1 rising, no EN
        pins[1] = 1'b0; ticks(5); pins[1] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h2, "F1 without EN");
        check(irq, 4'h0, "no irq without EN");
        write(FLAGS, 32'hF);

        // ---- the filter on input 0 (falling edge)
        write(CTRL, FILTER);
        pins[0] = 1'b0; ticks(6); pins[0] = 1'b1; ticks(30);
        read(FLAGS); check(rd, 32'h0, "a short bounce is filtered");
        pins[0] = 1'b0; ticks(10);
        read(FLAGS); check(rd, 32'h0, "not yet: two samples");
        ticks(40);
        read(FLAGS); check(rd, 32'h1, "F0 after the filter");

        // ---- a byte write: only CTRL bits 7..0
        write(CTRL, 32'hFFFF);
        io_be = 4'h1; write(CTRL, 32'h0000); io_be = 4'hF;
        read(CTRL);  check(rd, 32'hFF00, "io_be[0] writes bits 7..0 only");

        // ---- reset: all 0
        @(negedge clk) reset = 1'b1; ticks(2); @(negedge clk) reset = 1'b0; ticks(2);
        read(CTRL);  check(rd, 32'h0, "CTRL 0 after reset");
        check(irq, 4'h0, "no irq after reset");

        if (errors == 0) $display("PASS: extint");
        else             $display("%0d errors", errors);
        $finish;
    end
endmodule
