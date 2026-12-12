// perf_tb.v: tests perf.v against ten plain counters: random events (one of the four
// kinds each tick, the rest at random), reads now and then while it runs, a clear in
// the middle, then a stop and every counter read and compared.
//   iverilog -g2005 -o perf_tb.vvp perf_tb.v perf.v && vvp perf_tb.vvp
`timescale 1ns/1ps
module perf_tb;
    reg clk = 0, reset = 1;
    always #5 clk = ~clk;
    reg  [8:0]  ev = 0;
    reg         io_rd = 0, io_we = 0;
    reg  [5:0]  io_word = 0;
    reg  [31:0] io_wdata = 0;
    wire [31:0] io_rdata;
    perf dut (.clk(clk), .reset(reset), .ev(ev), .io_rd(io_rd), .io_we(io_we),
              .io_word(io_word), .io_wdata(io_wdata), .io_rdata(io_rdata));

    reg [31:0] ref [0:9];
    reg        run = 1;
    integer k, t, errors = 0, seed = 7;
    reg [31:0] got;

    // the model: counts what perf.v sees at each edge (ev of that tick, while run)
    always @(posedge clk)
        if (!reset && run) begin
            if (|ev[3:0]) ref[0] = ref[0] + 1;
            for (k = 0; k < 9; k = k + 1) if (ev[k]) ref[k+1] = ref[k+1] + 1;
        end

    task rd(input [5:0] w, output [31:0] v);   // an access: 2 ticks, the answer in the 2nd
        begin
            io_rd <= 1; io_word <= w; @(posedge clk);
            @(negedge clk) v = io_rdata; @(posedge clk);
            io_rd <= 0;
        end
    endtask
    task wr(input [31:0] v);
        begin
            io_rd <= 1; io_we <= 1; io_word <= 0; io_wdata <= v; @(posedge clk);
            io_we <= 0; @(posedge clk); io_rd <= 0;
        end
    endtask

    always @(posedge clk) begin                     // the events, at random
        ev[3:0] <= reset ? 4'b0 : (4'b0001 << ($random(seed) & 3));
        ev[8:4] <= reset ? 5'b0 : $random(seed);
    end

    initial begin
        for (k = 0; k < 10; k = k + 1) ref[k] = 0;
        repeat (3) @(posedge clk); reset <= 0;
        repeat (500) @(posedge clk);
        for (t = 0; t < 20; t = t + 1) begin rd(t % 11, got); repeat ($random(seed) & 15) @(posedge clk); end
        // a clear while running: the model starts again at the edge of the write
        io_rd <= 1; io_we <= 1; io_word <= 0; io_wdata <= 3; @(posedge clk);
        for (k = 0; k < 10; k = k + 1) ref[k] = 0;  // (the write's own tick is not counted)
        io_we <= 0; @(posedge clk); io_rd <= 0;
        repeat (3000) @(posedge clk);
        // stop, let the pre-counters empty, compare
        io_rd <= 1; io_we <= 1; io_word <= 0; io_wdata <= 0; @(posedge clk);
        run = 0; io_we <= 0; @(posedge clk); io_rd <= 0;
        repeat (30) @(posedge clk);
        for (k = 0; k < 10; k = k + 1) begin
            rd(k + 1, got);
            if (got !== ref[k]) begin errors = errors + 1; $display("counter %0d: %0d, expected %0d", k + 1, got, ref[k]); end
        end
        rd(0, got); if (got !== 0) begin errors = errors + 1; $display("CTRL %h", got); end
        if (ref[0] != ref[1] + ref[2] + ref[3] + ref[4]) begin errors = errors + 1; $display("model does not add up"); end
        $display("TICKS %0d STEPS %0d MEMWAIT %0d", ref[0], ref[1], ref[2]);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
