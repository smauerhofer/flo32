// extint_tb.v: tests extint.v, the four interrupt inputs: the edges (falling, rising,
// both), the low level, the clear by a 1 in FLAGS, IE and irq, PINS, and the filter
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

    localparam PINS = 3'd0, FLAGS = 3'd1, IE = 3'd2, MODE = 3'd3, FILTER = 3'd4;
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

        // ---- input 0, a falling edge (MODE 0): F without IE, no irq
        pins[0] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h1, "F0 on a fall");
        check(irq, 4'h0, "no irq: IE 0");
        read(PINS);  check(rd, 32'hE, "PINS input 0 low");
        write(IE, 32'hF);
        check(irq, 4'h1, "irq 0 with IE");
        write(FLAGS, 32'h1); read(FLAGS); check(rd, 32'h0, "F0 cleared");
        check(irq, 4'h0, "irq 0 after the clear");
        pins[0] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h0, "no F0 on a rise in MODE 0");

        // ---- input 1 rising (1), input 2 both (2), input 3 low (3)
        write(MODE, {2'd3, 2'd2, 2'd1, 2'd0});
        pins[1] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h0, "no F1 on a fall in MODE 1");
        pins[1] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h2, "F1 on a rise");
        write(FLAGS, 32'h2);
        pins[2] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h4, "F2 on a fall in MODE 2");
        write(FLAGS, 32'h4);
        pins[2] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h4, "F2 on a rise in MODE 2");
        write(FLAGS, 32'h4);
        pins[3] = 1'b0; ticks(5);
        read(FLAGS); check(rd, 32'h8, "F3 while low");
        write(FLAGS, 32'h8);
        read(FLAGS); check(rd, 32'h8, "F3 stays while low");
        check(irq, 4'h8, "irq 3 while low");
        pins[3] = 1'b1; ticks(5);
        read(FLAGS); check(rd, 32'h0, "F3 gone when high");

        // ---- the filter on input 0 (falling edges again)
        write(MODE, 32'h0);
        write(FILTER, 32'h1);
        pins[0] = 1'b0; ticks(6); pins[0] = 1'b1; ticks(30);
        read(FLAGS); check(rd, 32'h0, "a short bounce is filtered");
        pins[0] = 1'b0; ticks(10);
        read(FLAGS); check(rd, 32'h0, "not yet: two samples");
        ticks(40);
        read(FLAGS); check(rd, 32'h1, "F0 after the filter");
        read(FILTER); check(rd, 32'h1, "FILTER reads back");
        read(MODE);  check(rd, 32'h0, "MODE reads back");
        read(IE);    check(rd, 32'hF, "IE reads back");

        // ---- reset: all 0
        @(negedge clk) reset = 1'b1; ticks(2); @(negedge clk) reset = 1'b0; ticks(2);
        read(IE);    check(rd, 32'h0, "IE 0 after reset");
        check(irq, 4'h0, "no irq after reset");

        if (errors == 0) $display("PASS: extint");
        else             $display("%0d errors", errors);
        $finish;
    end
endmodule
