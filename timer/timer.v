// timer.v: two timers of the flo32 computer, for regular interrupts. They are the
// same; they differ only in their line of the interrupt controller:
//
//   timer 0  line 3, vector 19   the fast one: e.g. 1 ms (MS, TICKS, the scheduler)
//   timer 1  line 12, vector 28   the slow one: e.g. 100 ms or 1 s (the cursor's
//                                blink, time-outs, the clock)
//
// Each counts the processor's ticks down, 32 bits: from PERIOD - 1 to 0, then it
// sets its flag F and starts again at PERIOD - 1. So an event comes every PERIOD
// ticks, exactly, whatever the handler does and how late it comes: at 63 MHz from
// 15.9 ns (PERIOD 1) to 68 s (PERIOD 0 = 2^32); at 42 MHz from 23.8 ns to 102 s. FREQ says how many ticks are a
// second, so a program does not need to know the clock (63 MHz, or 42 MHz).
//
// ---------------------------------------------------------------- the registers
//   io_addr[5:2]  (0xFFFF_0700 + 4 * that)
//     0  T0CTRL      timer 0
//     1  T0PERIOD
//     2  T0COUNT
//     4  T1CTRL      timer 1
//     5  T1PERIOD
//     6  T1COUNT
//     8  FREQ        read: the processor's ticks per second (CLK_HZ)
//   the others read 0, writes are ignored
//
//   CTRL
//     bit 0  EN       1: it counts. A one-shot timer clears it at its event.
//     bit 1  IE       1: F interrupts (irq = F & IE)
//     bit 2  ONESHOT  1: at 0 it stops (EN = 0, COUNT stays 0) instead of starting again
//     bit 8  F        read: the count reached 0 since F was cleared
//     bit 9  OVR      read: it reached 0 again while F was still 1: an event was lost
//                     write: a 1 in bit 8 or 9 clears F or OVR; a 0 leaves it
//     bits 2..0 are written with io_be[0], the clears with io_be[1].
//
//   PERIOD  the ticks from one event to the next (0 = 2^32). A write also starts the
//           count again: COUNT = PERIOD - 1 (EN as it is). Write it before EN.
//   COUNT   read: the ticks left until the next event, minus 1 (0: in this tick).
//           write: sets it (the next event after COUNT + 1 ticks, with EN).
//   PERIOD and COUNT take the bytes io_be picks; the others stay.
//
//   After reset: all 0, nothing counts, no irq.
//
// A handler: write CTRL with F (and OVR) to clear, e.g. 0x303 (EN, IE kept), then
// EOI, RTI. The flag that an event sets wins over a clear in the same tick.
//
// The cache's handshake, as the board's registers (iodec.v): io_sel and the rest are
// held until io_ready; io_ready is a register, so an access takes two ticks; a write
// takes effect in the first.

module timer #(
    parameter [31:0] CLK_HZ = 32'd42_000_000
) (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    input  wire        io_sel,
    input  wire        io_we,
    input  wire [3:0]  io_be,
    input  wire [5:2]  io_addr,
    input  wire [31:0] io_wdata,
    output reg  [31:0] io_rdata,
    output reg         io_ready,

    output wire        irq0,           // timer 0: line 3 of the interrupt controller
    output wire        irq1            // timer 1: line 12
);
    wire we = io_sel & io_we & !io_ready;          // once, in the first tick

    wire [31:0] ctrl0, period0, count0, ctrl1, period1, count1;

    timer_one t0 (
        .clk(clk), .reset(reset),
        .we_ctrl(we & (io_addr == 4'd0)), .we_period(we & (io_addr == 4'd1)),
        .we_count(we & (io_addr == 4'd2)), .be(io_be), .wdata(io_wdata),
        .ctrl(ctrl0), .period(period0), .count(count0), .irq(irq0)
    );

    timer_one t1 (
        .clk(clk), .reset(reset),
        .we_ctrl(we & (io_addr == 4'd4)), .we_period(we & (io_addr == 4'd5)),
        .we_count(we & (io_addr == 4'd6)), .be(io_be), .wdata(io_wdata),
        .ctrl(ctrl1), .period(period1), .count(count1), .irq(irq1)
    );

    always @(posedge clk)
        if (reset) io_ready <= 1'b0;
        else       io_ready <= io_sel & !io_ready;

    always @*
        case (io_addr)
            4'd0:    io_rdata = ctrl0;
            4'd1:    io_rdata = period0;
            4'd2:    io_rdata = count0;
            4'd4:    io_rdata = ctrl1;
            4'd5:    io_rdata = period1;
            4'd6:    io_rdata = count1;
            4'd8:    io_rdata = CLK_HZ;
            default: io_rdata = 32'h0;
        endcase
endmodule

// One timer: its count, its period and its CTRL.
//
// The count is the output register of an ALU54D, the 54-bit adder of a DSP macro
// (timer_add54 below, since 2026-12-15): COUNT <= A + B, with B = -1 or 0. So the
// decrement, PERIOD - 1 at a reload and the write of COUNT are all that one adder (its
// low 32 bits; the bits above are not used), and the LUTs only pick A:
//   a write of PERIOD   COUNT = PERIOD' - 1      (PERIOD' the merged bytes)
//   a write of COUNT    COUNT = the merged bytes
//   the event (0, EN)   COUNT = PERIOD - 1, or 0 (one-shot)
//   a tick, EN          COUNT = COUNT - 1
//   else                COUNT stays (ce = 0)
// (Before: the count kept as COUNT + 1 in LUTs, with two 32-bit adders.)
module timer_one (
    input  wire        clk,
    input  wire        reset,
    input  wire        we_ctrl,
    input  wire        we_period,
    input  wire        we_count,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output wire [31:0] ctrl,
    output reg  [31:0] period,
    output wire [31:0] count,
    output wire        irq
);
    reg en, ie, oneshot, f, ovr;

    // the bytes be picks from new, the others from old
    function [31:0] merge(input [31:0] old, input [31:0] new, input [3:0] be);
        merge = { be[3] ? new[31:24] : old[31:24], be[2] ? new[23:16] : old[23:16],
                  be[1] ? new[15:8]  : old[15:8],  be[0] ? new[7:0]   : old[7:0] };
    endfunction

    wire        event_hit  = en & (count == 32'd0);
    wire        clear_f    = we_ctrl & be[1] & wdata[8];
    wire        clear_ovr  = we_ctrl & be[1] & wdata[9];

    assign ctrl = {22'h0, ovr, f, 5'h0, oneshot, ie, en};
    assign irq  = f & ie;

    // the count: a write first, then the event, then a tick (as before)
    wire [31:0] new_period = merge(period, wdata, be);
    wire        reload     = event_hit & !oneshot;
    wire [31:0] cnt_a = we_period ? new_period :
                        we_count  ? merge(count, wdata, be) :
                        event_hit ? (oneshot ? 32'h0 : period) :
                                    count;
    wire        minus1 = we_period | (!we_count & (reload | (!event_hit & en)));
    wire        cnt_ce = we_period | we_count | en;

    timer_add54 #(.W(32)) cnt (
        .clk(clk), .reset(reset), .ce(cnt_ce),
        .a(cnt_a), .b({32{minus1}}), .q(count));

    always @(posedge clk)
        if (reset) begin
            en <= 1'b0; ie <= 1'b0; oneshot <= 1'b0; f <= 1'b0; ovr <= 1'b0;
            period <= 32'h0;
        end else begin
            if (we_period)
                period <= new_period;

            // CTRL: a one-shot stops at its event; a write of EN in the same tick wins
            if (event_hit & oneshot) en <= 1'b0;
            if (we_ctrl & be[0]) begin
                en      <= wdata[0];
                ie      <= wdata[1];
                oneshot <= wdata[2];
            end

            // the flags: set by the event (it wins over a clear), cleared by a 1
            f   <= (f & !clear_f) | event_hit;
            ovr <= (ovr & !clear_ovr) | (event_hit & f & !clear_f);
        end
endmodule

// timer_add54: q <= a + b (W bits, at most 54), in one DSP macro's ALU54D: mode 2 (A + B
// + CASI, CASI = 0), only its output register used, synchronous reset to 0, ce holds
// q. As perf_add54 in ../cpu/perf.v and blit_add54 in ../display/blitter.v.
//   Synthesis (yosys defines SYNTHESIS): the ALU54D; with FLO32_NODSP defined (yosys
//   -D FLO32_NODSP) the same in LUTs instead. Simulation: always the LUT version.
module timer_add54 #(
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
`define TIMER_ADD54_DSP
`endif
`endif
`ifdef TIMER_ADD54_DSP
    wire [53:0] dout;
    ALU54D #(
        .AREG(1'b0), .BREG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0),
        .ACCLOAD_REG(1'b0), .OUT_REG(1'b1), .B_ADD_SUB(1'b0), .C_ADD_SUB(1'b0),
        .ALUD_MODE(2), .ALU_RESET_MODE("SYNC")
    ) dsp (
        .A({{(54-W){1'b0}}, a}), .B({{(54-W){b[W-1]}}, b}), .ASIGN(1'b0), .BSIGN(1'b0),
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
