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
//   +28  LOADS     loads done (from the bus or the store buffer)
//   +32  STORES    stores done (into the store buffer, or to the I/O)
//   +36  FORWARDS  loads answered by the store buffer
//   +40  SBWAIT    ticks stage 4 waited for the store buffer (part of MEMWAIT)
//
// The counters go round at 2^32 (102 s at 42 MHz).
//
// ---------------------------------------------------------------- how (small)
// Ten 32-bit adders would cost about 330 carry cells and 350 LUTs, more than the
// nearly full chip has to spare. So each event has a small counter of 5 bits (pre),
// and one 32-bit adder adds them, one counter a tick in turn (rr: 0 .. 9), into the
// totals, which are in distributed RAM (RAM16SDP4). A counter's pre is emptied every
// 10 ticks (one more for each tick of a read), so 5 bits never run over. A read gives
// the total without what is still in pre: up to about 10 events behind. Stop first
// (CTRL = 0) and read a few ticks later, and every count is exact and they add up:
// FORTH's PERF-STOP and PERF@ are far more than 10 ticks apart.
//
// A clear (or reset) empties every pre at once and then writes each total afresh
// (0 + its pre) on its next turn: exact from the clear on.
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
    output wire [31:0] io_rdata
);
    localparam N = 10;                 // TICKS and the 9 events

    reg         run;
    reg  [3:0]  rr;                    // whose turn: counter rr
    reg  [3:0]  clr_left;              // turns left that write a total afresh (clear)
    wire        clearing = (clr_left != 4'd0);
    wire        ctrl_we  = io_we & (io_word == 6'd0);
    wire        clear    = reset | (ctrl_we & io_wdata[1]);
    wire        turn     = !io_rd;     // a read has the RAM's read port this tick

    // each tick counted is one of the four kinds (ev[3:0]): TICKS counts those, so
    // they always add up (not the tick of reset, in which ev is 0)
    wire [N-1:0] inc = {ev, |ev[3:0]};

    // ---- the pre-counters
    wire [4:0] pre [0:N-1];
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : p
            reg [4:0] v;
            wire      e = run & inc[i];
            always @(posedge clk)
                if (clear)                    v <= 5'd0;
                else if (turn && rr == i)     v <= {4'd0, e};          // added now
                else if (e)                   v <= v + 5'd1;
            assign pre[i] = v;
        end
    endgenerate

    // ---- the totals: distributed RAM, read without a clock, written at the edge
    reg  [31:0] tot [0:15];
    wire [5:0]  rword = io_word - 6'd1;
    wire [3:0]  raddr = io_rd ? rword[3:0] : rr;
    wire [31:0] rdat  = tot[raddr];
    always @(posedge clk)
        if (turn)
            tot[rr] <= (clearing ? 32'd0 : rdat) + {27'd0, pre[rr]};

    always @(posedge clk) begin
        if (reset)        run <= 1'b1;
        else if (ctrl_we) run <= io_wdata[0];
        if (reset)        rr  <= 4'd0;
        else if (turn)    rr  <= (rr == N - 1) ? 4'd0 : rr + 4'd1;
        if (clear)        clr_left <= N;
        else if (turn && clearing) clr_left <= clr_left - 4'd1;
    end

    assign io_rdata = (io_word == 6'd0)                  ? {31'h0, run} :
                      (io_word >= 6'd1 && io_word <= N)  ? rdat : 32'h0;
endmodule
