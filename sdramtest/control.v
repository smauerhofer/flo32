// control.v: what the test does, step by step.
//
//   1. For each of the 16 phases: hold the SDRAM controller in reset, set the phase,
//      wait 2 ** 18 ticks (about 2 ms), one run over the 8 MB, print the counts.
//   2. For each RD_LAT: the longest row of phases without an error (phase 15 and 0
//      are neighbours). The best RD_LAT is the one with the longest; the best phase
//      is the middle of it.
//   3. With these two, run after run, and a line after every 16. The wrong words are
//      counted from the start, so a single one is never lost.
//
// again (S1) starts over at 1, from anywhere.
module control #(
    parameter RD_LAT = 5                // the controller's
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        again,

    output reg  [3:0]  phase,           // the SDRAM's clock, in 16ths of a period
    output reg         mem_reset,       // the controller and the tester

    output reg         t_start, t_clear,
    output reg  [15:0] t_run,
    input  wire        t_done,
    output reg  [2:0]  sel,             // the column: RD_LAT - 6 + sel
    input  wire [255:0] err,            // see tester.v

    output reg         r_start,
    output reg  [2:0]  r_msg,
    input  wire        r_busy,
    output wire [3:0]  r_lat,
    output wire [4:0]  r_width,
    output reg  [15:0] r_pass
);
    // the texts of report.v
    localparam [2:0] M_HELLO = 3'd0, M_HEAD = 3'd1, M_ROW = 3'd2, M_BEST = 3'd3,
                     M_NONE  = 3'd4, M_PASS = 3'd5;

    localparam [3:0] C_HELLO = 4'd0,
                     C_HEAD  = 4'd1,
                     C_SETUP = 4'd2,    // a new phase: wait with the controller in reset
                     C_RUN   = 4'd3,
                     C_ROW   = 4'd4,
                     C_NEXT  = 4'd5,
                     C_LOAD  = 4'd6,    // the best: for each RD_LAT ...
                     C_WIDTH = 4'd7,    // ... its longest row
                     C_KEEP  = 4'd8,
                     C_FIRST = 4'd9,    // where the best one starts
                     C_BEST  = 4'd10,
                     C_LONG  = 4'd11,   // 3.: a run is under way
                     C_PASS  = 4'd12,
                     C_STOP  = 4'd13;

    reg [3:0]  state;
    reg        say;                     // print r_msg, then go on in state
    reg        said;                    // ... it has been started
    reg [18:0] wait_t;
    reg        long;                    // in step 3
    reg [3:0]  runs;                    // runs since the last line of step 3
    reg        fresh;                   // the next run is the first of step 3

    reg [15:0] ok [0:7];                // of each column, bit p: no error in phase p
    integer    i, j;

    // ---------------------------------------------------------------- the longest row
    // row & (row turned by one), again and again, until nothing is left: the number of
    // steps is the length, and what was left before the last step marks the starts.
    reg [2:0]  k;                       // the column
    reg [15:0] row, row_was;
    reg [4:0]  width;
    reg [4:0]  best_width;
    reg [15:0] best_row;
    reg [2:0]  best_k;
    reg [3:0]  first;
    wire [4:0] half = (best_width - 1'b1) >> 1;

    assign r_lat   = RD_LAT - 6 + sel;
    assign r_width = best_width;

    reg [7:0] zero;                     // the counts are 0 (they stand still by then)
    always @(posedge clk)
        for (i = 0; i < 8; i = i + 1) zero[i] <= (err[32*i +: 32] == 32'd0);

    always @(posedge clk) begin
        t_start <= 1'b0;
        r_start <= 1'b0;

        if (reset | again) begin
            state     <= C_HELLO;
            say       <= 1'b0;
            said      <= 1'b0;
            phase     <= 4'd0;
            mem_reset <= 1'b1;
            wait_t    <= 19'd0;
            long      <= 1'b0;
            sel       <= 3'd0;
            t_clear   <= 1'b1;
            r_pass    <= 16'd0;
            runs      <= 4'd0;
            fresh     <= 1'b0;
            best_width<= 5'd0;
            if (reset) t_run <= 16'd0;  // again: goes on, so no run's words repeat
        end else if (say) begin
            // one line: wait for the printer, start it, wait until it is done
            if (!said) begin
                if (!r_busy) begin
                    r_start <= 1'b1;
                    said    <= 1'b1;
                end
            end else if (!r_start && !r_busy) begin
                say  <= 1'b0;
                said <= 1'b0;
            end
        end else case (state)
            C_HELLO: begin r_msg <= M_HELLO; say <= 1'b1; state <= C_HEAD;  end
            C_HEAD:  begin r_msg <= M_HEAD;  say <= 1'b1; state <= C_SETUP; end

            // ---------------------------------------------------- 1. the phases
            C_SETUP: begin
                mem_reset <= 1'b1;
                wait_t    <= wait_t + 1'b1;
                if (wait_t[18]) begin
                    wait_t    <= 19'd0;
                    mem_reset <= 1'b0;
                    state     <= C_RUN;
                end
            end
            C_RUN: begin                // the request waits until the SDRAM is ready
                t_start <= 1'b1;
                t_clear <= !long | fresh;
                fresh   <= 1'b0;
                t_run   <= t_run + 1'b1;
                state   <= long ? C_LONG : C_ROW;
            end
            C_ROW:
                if (t_done) begin
                    r_msg <= M_ROW;
                    say   <= 1'b1;
                    state <= C_NEXT;
                end
            C_NEXT: begin               // printed: the counts have stood still long
                for (j = 0; j < 8; j = j + 1) ok[j][phase] <= zero[j];
                phase      <= phase + 1'b1;
                k          <= 3'd0;
                state      <= (phase == 4'd15) ? C_LOAD : C_SETUP;
            end

            // ---------------------------------------------------- 2. the best
            C_LOAD: begin
                row     <= ok[k];
                row_was <= 16'd0;
                width   <= 5'd0;
                state   <= C_WIDTH;
            end
            C_WIDTH:
                if (row == 16'd0 || width == 5'd16)
                    state <= C_KEEP;
                else begin
                    row_was <= row;
                    row     <= row & {row[0], row[15:1]};
                    width   <= width + 1'b1;
                end
            C_KEEP: begin
                if (width > best_width) begin
                    best_width <= width;
                    best_row   <= row_was;
                    best_k     <= k;
                end
                k     <= k + 1'b1;
                first <= 4'd0;
                state <= (k == 3'd7) ? C_FIRST : C_LOAD;
            end
            C_FIRST:
                if (best_width == 5'd0) begin
                    r_msg <= M_NONE;
                    say   <= 1'b1;
                    state <= C_STOP;
                end else if (best_row[0]) begin
                    phase <= first + half[3:0];
                    sel   <= best_k;
                    state <= C_BEST;
                end else begin
                    best_row <= best_row >> 1;
                    first    <= first + 1'b1;
                end
            C_BEST: begin
                r_msg <= M_BEST;
                say   <= 1'b1;
                long  <= 1'b1;
                fresh <= 1'b1;
                state <= C_SETUP;
            end

            // ---------------------------------------------------- 3. run after run
            C_LONG:
                if (t_done) begin
                    runs  <= runs + 1'b1;
                    state <= C_RUN;
                    if (runs == 4'd15) begin
                        r_pass <= r_pass + 1'b1;
                        state  <= C_PASS;
                    end
                end
            C_PASS: begin
                r_msg <= M_PASS;
                say   <= 1'b1;
                state <= C_RUN;
            end

            C_STOP: ;                   // nothing works: wait for S1
            default: state <= C_HELLO;
        endcase
    end
endmodule
