// perf.v: the performance counters of the flo32 processor (2026-12-11). Ten 32-bit
// counters of the processor's ticks and of what the pipeline does in them, read by
// FORTH (editor.fs: PERF-START PERF-STOP PERF@ .PERF PERF), to see where the time goes.
//
// The events come from cpu.v (perf), through a register there: each is a tick of
// the processor's clock in which it happened. Every tick counted is exactly one of
// STEPS, MEMWAIT, LUWAIT and EMPTY, so they add up to TICKS:
//
//   +0   CTRL      bit 0 RUN: 1 = counting (after reset 1). Write: bit 0 = RUN,
//                  bit 1 = 1 clears every counter (in the same write)
//   +4   TICKS     ticks while RUN
//   +8   STEPS     an instruction (or one step of a longer one: CONS, LPUSH, ...) went
//                  from execute on to stage 4
//   +12  MEMWAIT   stage 4 held the pipeline: a load, an I/O access, the store buffer
//   +16  LUWAIT    execute waited for a load in stage 4 (load-use), or WAIT
//   +20  EMPTY     execute had no instruction: fetch or decode had none ready (after a
//                  jump, while fetch reads a line)
//   +24  JUMPS     execute sent fetch elsewhere: a jump or call taken, RET, INTR, EXC
//   +28  LOADS     loads done (from the bus, the store buffer or the stack cache)
//   +32  STORES    stores done (into the store buffer, or to the I/O)
//   +36  FORWARDS  loads answered by the store buffer or the stack cache (they wait for
//                  no bus)
//   +40  SBWAIT    ticks stage 4 waited for the store buffer (part of MEMWAIT)
//
// The counters go round at 2^32 (102 s at 42 MHz).
//
// ---------------------------------------------------------------- how (on the DSPs)
// Since 2026-12-15 each counter is the output register of one ALU54D, the 54-bit adder
// of a DSP macro of the chip (perf_add54 below): q <= q + event, every tick. So the
// counters take no LUTs of their own, only their read (the mux of the ten), and they
// are exact at every tick (before, 5-bit pre-counters were added into totals in
// distributed RAM one a tick in turn, up to 10 events behind). They take 10 of the
// chip's 24 DSP macros (each ALU54D a whole macro): with PERF = 1 only.
//
// A clear (or reset) sets every counter to 0 (the ALU54D's synchronous RESET): the
// events of that tick are not counted.
//
// The bus: io_rd is 1 for the whole of an access to these registers (the I/O
// decoder answers in the tick after io_sel); io_we in the first tick of a write.

module perf (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    input  wire [8:0]  ev,             // from cpu.v: perf

    input  wire        io_rd,          // an access to the registers is going on
    input  wire        io_we,          // a write to them, this tick
    input  wire [5:0]  io_word,        // the word: io_addr[7:2]
    input  wire [31:0] io_wdata,
    output reg  [31:0] io_rdata
);
    localparam N = 10;                 // TICKS and the 9 events

    reg         run;
    wire        ctrl_we  = io_we & (io_word == 6'd0);
    wire        clear    = reset | (ctrl_we & io_wdata[1]);

    // each tick counted is one of the four kinds (ev[3:0]): TICKS counts those, so
    // they always add up (not the tick of reset, in which ev is 0)
    wire [N-1:0] inc = {ev, |ev[3:0]};

    wire [31:0] cnt [0:N-1];
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : c
            perf_add54 #(.W(32)) acc (
                .clk(clk), .reset(clear), .ce(1'b1),
                .a(cnt[i]), .b({31'h0, run & inc[i]}), .q(cnt[i]));
        end
    endgenerate

    always @(posedge clk)
        if (reset)        run <= 1'b1;
        else if (ctrl_we) run <= io_wdata[0];

    always @*
        case (io_word)
            6'd0:    io_rdata = {31'h0, run};
            6'd1:    io_rdata = cnt[0];
            6'd2:    io_rdata = cnt[1];
            6'd3:    io_rdata = cnt[2];
            6'd4:    io_rdata = cnt[3];
            6'd5:    io_rdata = cnt[4];
            6'd6:    io_rdata = cnt[5];
            6'd7:    io_rdata = cnt[6];
            6'd8:    io_rdata = cnt[7];
            6'd9:    io_rdata = cnt[8];
            6'd10:   io_rdata = cnt[9];
            default: io_rdata = 32'h0;
        endcase
endmodule

// perf_add54: q <= a + b (W bits, at most 54), in one DSP macro's ALU54D: mode 2 (A + B
// + CASI, CASI = 0), only its output register used, synchronous reset to 0, ce holds
// q. The same in timer.v (timer_add54) and blitter.v (blit_add54), each named for its
// file, so every Makefile that builds one of them needs no extra file.
//   Synthesis (yosys defines SYNTHESIS): the ALU54D; with FLO32_NODSP defined (yosys
//   -D FLO32_NODSP) the same in LUTs instead. Simulation: always the LUT version.
module perf_add54 #(
    parameter W = 32
) (
    input  wire         clk,
    input  wire         reset,         // synchronous: q = 0
    input  wire         ce,            // 0: q stays
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    output wire [W-1:0] q
);
`ifdef SYNTHESIS
`ifndef FLO32_NODSP
`define PERF_ADD54_DSP
`endif
`endif
`ifdef PERF_ADD54_DSP
    wire [53:0] dout;
    ALU54D #(
        .AREG(1'b0), .BREG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0),
        .ACCLOAD_REG(1'b0), .OUT_REG(1'b1), .B_ADD_SUB(1'b0), .C_ADD_SUB(1'b0),
        .ALUD_MODE(2), .ALU_RESET_MODE("SYNC")
    ) dsp (
        .A({{(54-W){1'b0}}, a}), .B({{(54-W){1'b0}}, b}), .ASIGN(1'b0), .BSIGN(1'b0),
        .ACCLOAD(1'b0), .CASI(55'h0), .CLK(clk), .CE(ce | reset), .RESET(reset),
        .DOUT(dout), .CASO()
    );
    assign q = dout[W-1:0];
`else
    reg [W-1:0] r;
    always @(posedge clk)
        if (reset)   r <= {W{1'b0}};
        else if (ce) r <= a + b;
    assign q = r;
`endif
endmodule
