// report.v: the test's texts, sent over the serial port, 115,200 baud 8N1.
//
// start with msg sends one text; busy is 1 until its last bit is out. The texts are 64
// bytes each in a memory, their unused bytes (in front) 0 and skipped. A byte below 10
// stands for a number, put in as it is at that moment:
//
//   1 the phase, 1 hex digit          5 the wrong words of the column chosen, 8 hex
//   2 RD_LAT, 1 hex digit               digits, or "ok" if there are none
//   3 the width, 2 decimal digits     6 the data bits that were wrong, 8 hex digits
//   4 the pass, 4 hex digits          16 .. 23 as 5, of column 0 .. 7
//
// (10 and 13 are the new line itself.)
module report #(
    parameter MHZ    = 126,
    parameter RD_NEG = 0,
    parameter IOREG  = 1,
    parameter RD_LAT = 5
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [2:0]  msg,
    output wire        busy,

    input  wire [3:0]  phase,
    input  wire [3:0]  lat,
    input  wire [4:0]  width,
    input  wire [15:0] pass,
    input  wire [2:0]  sel,
    input  wire [255:0] err,
    input  wire [31:0] bad,

    output wire        tx
);
    // ================================================================ the texts
    localparam [15:0] NL    = {8'd13, 8'd10};
    localparam [23:0] T_MHZ = (MHZ == 126) ? "126" : (MHZ == 108) ? "108" : " 84";
    localparam [7:0]  T_NEG = RD_NEG ? "1" : "0";
    localparam [7:0]  T_IOR = IOREG ? "1" : "0";
    function [7:0] hex(input integer n);
        hex = (n < 10) ? "0" + n : "A" + n - 10;
    endfunction
    localparam integer L = RD_LAT - 6;                      // column 0's RD_LAT

    localparam [511:0] M0 = {NL, NL, "flo32 SDRAM test: ", T_MHZ, " MHz, CAS 3, IOREG ", T_IOR,
                          ", RD_NEG ", T_NEG};
    // M1 is longer than 64 bytes with its spaces, so a byte 9 stands for 8 of them
    localparam [511:0] M1 = {NL, "RD_LAT ", 8'd9, hex(L), 8'd9, hex(L + 1), 8'd9, hex(L + 2), 8'd9,
                             hex(L + 3), 8'd9, hex(L + 4), 8'd9, hex(L + 5), 8'd9, hex(L + 6), 8'd9, hex(L + 7)};
    localparam [511:0] M2 = {NL, "phase ", 8'd1, " ", 8'd16, " ", 8'd17, " ", 8'd18, " ", 8'd19, " ",
                             8'd20, " ", 8'd21, " ", 8'd22, " ", 8'd23};
    localparam [511:0] M3 = {NL, "best: phase ", 8'd1, ", RD_LAT ", 8'd2, ", width ", 8'd3, " of 16"};
    localparam [511:0] M4 = {NL, "no phase works"};
    localparam [511:0] M5 = {NL, "pass ", 8'd4, ": phase ", 8'd1, ", RD_LAT ", 8'd2,
                             ", wrong words ", 8'd5, ", bits ", 8'd6};
    localparam [8*512-1:0] ALL = {1024'd0, M5, M4, M3, M2, M1, M0};

    // the byte p of text m is ALL's byte 64 m + 63 - p (a text's first byte is on top)
    reg [7:0] text [0:511];
    integer i;
    initial for (i = 0; i < 512; i = i + 1)
        text[i] = ALL[8 * ((i / 64) * 64 + 63 - (i % 64)) +: 8];

    // ================================================================ the sender
    localparam integer DIV = (MHZ * 1000000 + 57600) / 115200;      // ticks a bit
    reg  [9:0]  sh;                     // the bits still to go, the next one in bit 0
    reg  [3:0]  bits;                   // how many
    reg  [11:0] div;
    reg         put;                    // one tick: send ch
    reg  [7:0]  ch;
    assign tx = sh[0];
    always @(posedge clk)
        if (reset) begin
            sh   <= 10'h3FF;
            bits <= 4'd0;
            div  <= 12'd0;
        end else if (put) begin
            sh   <= {1'b1, ch, 1'b0};
            bits <= 4'd10;
            div  <= DIV - 1;
        end else if (bits != 0) begin
            if (div == 0) begin
                sh   <= {1'b1, sh[9:1]};
                bits <= bits - 1'b1;
                div  <= DIV - 1;
            end else
                div <= div - 1'b1;
        end

    // ================================================================ a text
    localparam [2:0] R_IDLE = 3'd0, R_READ = 3'd1, R_BYTE = 3'd2, R_NUM = 3'd3,
                     R_DIGIT = 3'd4, R_WAIT = 3'd5;
    reg  [2:0]  state;
    reg  [8:0]  at;                     // the byte in text
    reg  [7:0]  c_mem;                  // the byte out of the memory ...
    reg  [7:0]  c;                      // ... and a tick later: the memory is slow
    reg  [31:0] num;                    // a number, its next digit on top
    reg  [3:0]  left;                   // its digits still to go
    reg         count;                  // a count: 0 is written "ok"
    reg         blank;                  // 8 spaces
    reg         ok;                     // ... and this one is 0
    assign busy = (state != R_IDLE);

    always @(posedge clk) begin
        c_mem <= text[at];
        c     <= c_mem;
    end

    // the eight counts and bad, the one c asks for: ticks of their own, as it is wide
    reg  [31:0] pick, wide;
    reg  [2:0]  col;
    always @(posedge clk) begin
        col  <= c[4] ? c[2:0] : sel;
        pick <= err[32*col +: 32];
        wide <= (c == 8'd6) ? bad : pick;
    end

    wire [4:0] ones = (width >= 5'd10) ? width - 5'd10 : width;
    wire [3:0] d    = num[31:28];

    always @(posedge clk) begin
        put <= 1'b0;
        if (reset)
            state <= R_IDLE;
        else case (state)
            R_IDLE: begin
                at   <= {msg, 6'd0};
                left <= 4'd0;
                if (start) state <= R_READ;
            end
            R_READ: begin                           // at, c_mem, c, col, pick, wide: a tick each
                left  <= left + 1'b1;               // counts them
                if (left == 4'd6) begin
                    left  <= 4'd0;
                    state <= R_BYTE;
                end
            end
            R_BYTE: begin
                count <= 1'b0;
                blank <= 1'b0;
                state <= R_NUM;
                case (c)
                    8'd1:  begin num <= {phase, 28'd0};          left <= 4'd1; end
                    8'd2:  begin num <= {lat, 28'd0};            left <= 4'd1; end
                    8'd3:  begin num <= {3'd0, width >= 5'd10, ones[3:0], 24'd0};
                                                                 left <= 4'd2; end
                    8'd4:  begin num <= {pass, 16'd0};           left <= 4'd4; end
                    8'd5, 8'd16, 8'd17, 8'd18, 8'd19, 8'd20, 8'd21, 8'd22, 8'd23:
                           begin num <= wide; count <= 1'b1;     left <= 4'd8; end
                    8'd6:  begin num <= wide;                    left <= 4'd8; end
                    8'd9:  begin blank <= 1'b1;                  left <= 4'd8; end
                    8'd0:  state <= R_WAIT;                      // nothing to send
                    default: begin ch <= c; put <= 1'b1; state <= R_WAIT; end
                endcase
            end
            R_NUM: begin
                ok    <= count & (num == 0);
                state <= R_DIGIT;
            end
            R_DIGIT: begin
                if (blank)   ch <= " ";
                else if (ok) ch <= (left == 4'd2) ? "o" : (left == 4'd1) ? "k" : " ";
                else         ch <= (d < 4'd10) ? {4'h3, d} : {4'h0, d} + 8'd55;
                put   <= 1'b1;
                num   <= num << 4;
                left  <= left - 1'b1;
                state <= R_WAIT;
            end
            R_WAIT:                                 // until the byte is out
                if (!put && bits == 0) begin
                    if (left != 0)
                        state <= R_DIGIT;
                    else if (at[5:0] == 6'd63)
                        state <= R_IDLE;
                    else begin
                        at    <= at + 1'b1;
                        state <= R_READ;
                    end
                end
            default: state <= R_IDLE;
        endcase
    end
endmodule
