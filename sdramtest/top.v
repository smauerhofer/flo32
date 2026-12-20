// top.v: a test of the SDRAM at 126 MHz on the Tang Nano 20K, on its own (no flo32
// computer around it). It asks one question: with which phase of the SDRAM's clock,
// and which RD_LAT, does ../cache/sdram.v read and write without errors?
//
//   pll.v       the fast clock and the SDRAM's clock, its phase set while running
//   control.v   tries the 16 phases, picks the best one, then tests with it forever
//   tester.v    fills the 8 MB with random words, reads them back, counts wrong words
//   report.v    the texts, over the serial port (115,200 baud 8N1)
//
// S1 starts the test over. See README.md for how to read the result.
module top #(
    parameter MHZ    = 126,             // the SDRAM's clock: 126, 108 or 84
    parameter IOREG  = 1,               // 1: sdram.v's registers in the pins' I/O cells
    parameter RD_NEG = 0                // 1: sdram.v takes the data half a tick earlier
) (
    input  wire        clk,             // the board's 27 MHz
    input  wire        btn1,            // S1, 1 = pressed
    output wire        uart_tx,

    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_wen_n,
    output wire [3:0]  O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    inout  wire [31:0] IO_sdram_dq
);
    // The controller is built for one RD_LAT. The tester finds out from the words that
    // come back which RD_LAT, from 6 less to 1 more, would have been right (see
    // tester.v): 4 .. B (11).
    localparam CAS    = 3;
    localparam RD_LAT = 10;

    wire       fclk, sclk, locked;
    wire [3:0] phase;
    pll #(.MHZ(MHZ)) clocks (
        .clk(clk), .phase(phase), .fclk(fclk), .sclk(sclk), .locked(locked)
    );

    // ================================================================ reset
    // Until the PLL has been locked for 2 ** 29 ticks, 4 s: time to open the terminal after
    // make flash. Once only: a change of the
    // phase must not start the test over, whatever the lock signal does then.
    reg [1:0]  lock_s = 2'b00;
    reg [29:0] por    = 30'd0;
    reg        reset  = 1'b1;
    always @(posedge fclk) begin
        lock_s <= {lock_s[0], locked};
        if (!por[29]) por <= lock_s[1] ? por + 1'b1 : 30'd0;
        reset <= !por[29];
    end

    reg [1:0] btn_s = 2'b00;
    always @(posedge fclk) btn_s <= {btn_s[0], btn1};

    // ================================================================ the parts
    wire         mem_reset, t_start, t_clear, t_done;
    wire [15:0]  t_run;
    wire [2:0]   sel;
    wire [255:0] err;
    wire [31:0]  bad;
    wire         r_start, r_busy;
    wire [2:0]   r_msg;
    wire [3:0]   r_lat;
    wire [4:0]   r_width;
    wire [15:0]  r_pass;

    control #(.RD_LAT(RD_LAT)) ctl (
        .clk(fclk), .reset(reset), .again(btn_s[1]),
        .phase(phase), .mem_reset(mem_reset),
        .t_start(t_start), .t_clear(t_clear), .t_run(t_run), .t_done(t_done),
        .sel(sel), .err(err),
        .r_start(r_start), .r_msg(r_msg), .r_busy(r_busy),
        .r_lat(r_lat), .r_width(r_width), .r_pass(r_pass)
    );

    wire         req, we, ack, vreq, vvalid, vack;
    wire [22:4]  addr, vaddr;
    wire [127:0] wline;
    wire [6:0]   vcount;
    wire [31:0]  vword;

    tester test (
        .clk(fclk), .reset(mem_reset),
        .start(t_start), .clear(t_clear), .run(t_run), .done(t_done),
        .sel(sel), .err(err), .bad(bad),
        .req(req), .we(we), .addr(addr), .wline(wline), .ack(ack),
        .vreq(vreq), .vaddr(vaddr), .vcount(vcount),
        .vword(vword), .vvalid(vvalid), .vack(vack)
    );

    report #(.MHZ(MHZ), .RD_NEG(RD_NEG), .IOREG(IOREG), .RD_LAT(RD_LAT)) rep (
        .clk(fclk), .reset(reset),
        .start(r_start), .msg(r_msg), .busy(r_busy),
        .phase(phase), .lat(r_lat), .width(r_width), .pass(r_pass), .sel(sel),
        .err(err), .bad(bad),
        .tx(uart_tx)
    );

    sdram #(
        .CLK_MHZ(MHZ), .CAS(CAS), .RD_LAT(RD_LAT), .EXT_CLK(1), .RD_NEG(RD_NEG),
        .IOREG(IOREG)
    ) ram (
        .clk(fclk), .clk_sdram(sclk), .reset(mem_reset),
        .req(req), .we(we), .addr(addr), .wline(wline), .wbe(16'hFFFF), .rvalid(), .ridx(), .ack(ack),
        .vreq(vreq), .vaddr(vaddr), .vcount(vcount),
        .vword(vword), .vvalid(vvalid), .vack(vack),
        // no blitter
        .breq(1'b0), .bwe(1'b0), .baddr(19'd0), .bcount(2'd1), .bvalid(), .back(),
        .bwtake(), .bwi(), .bwdata(32'd0), .bwbe(4'b0000),
        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_ras_n(O_sdram_ras_n),
        .O_sdram_cas_n(O_sdram_cas_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm), .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba), .IO_sdram_dq(IO_sdram_dq)
    );
endmodule
