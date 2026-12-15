// mul.v: the 32 x 32 -> 64 multiplier of the flo32 processor, on the on-chip
// multiplier of the GW2AR (one MULT36X36: 4 of the 18 x 18 multipliers).
//
//   p = a * b, 64 bits. sgn = 0: unsigned; 1: signed (two's complement). No clock:
//   all the primitive's registers are bypassed, so the product is ready in the same
//   tick.
//
// Simulation: iverilog has no model of MULT36X36, so with FLO32_SIM defined (the
// Makefiles pass -DFLO32_SIM) the same product is written as a plain multiply.

module mul (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        sgn,            // 1: signed
    output wire [63:0] p
);
`ifdef FLO32_SIM
    // 33 bits, signed: the 32 bits with a sign bit (0 when unsigned)
    wire signed [32:0] sa = $signed({sgn & a[31], a});
    wire signed [32:0] sb = $signed({sgn & b[31], b});
    wire signed [65:0] sp = sa * sb;
    assign p = sp[63:0];
`else
    // 36-bit inputs: the 32 bits, extended by 4 sign bits (or 0s when unsigned)
    wire [35:0] a36 = {{4{sgn & a[31]}}, a};
    wire [35:0] b36 = {{4{sgn & b[31]}}, b};
    wire [71:0] dout;

    MULT36X36 #(
        .AREG(1'b0), .BREG(1'b0), .OUT0_REG(1'b0), .OUT1_REG(1'b0),
        .PIPE_REG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0),
        .MULT_RESET_MODE("SYNC")
    ) dsp (
        .A(a36), .B(b36), .ASIGN(sgn), .BSIGN(sgn),
        .CE(1'b1), .CLK(1'b0), .RESET(1'b0),
        .DOUT(dout)
    );

    assign p = dout[63:0];
`endif
endmodule

// shmul: the multiplier of the shifter (alu.v, since 2026-12-15): a second MULT36X36,
// for a * 2^k. The same as mul, but b is always zero-extended (b may be 2^31, which as
// a signed 32-bit number would be negative): b36 = {4'b0, b}, so with sgn = 1 a is
// signed and b, positive in its 36 bits, stays positive. Both signs as mul (ASIGN =
// BSIGN = sgn), as SMUL uses the chip's multiplier.
module shmul (
    input  wire [31:0] a,
    input  wire [31:0] b,              // unsigned
    input  wire        sgn,            // 1: a is signed
    output wire [63:0] p
);
`ifdef FLO32_SIM
    wire signed [32:0] sa = $signed({sgn & a[31], a});
    wire signed [33:0] sb = $signed({2'b00, b});
    wire signed [66:0] sp = sa * sb;
    assign p = sp[63:0];
`else
    wire [35:0] a36 = {{4{sgn & a[31]}}, a};
    wire [35:0] b36 = {4'b0000, b};
    wire [71:0] dout;

    MULT36X36 #(
        .AREG(1'b0), .BREG(1'b0), .OUT0_REG(1'b0), .OUT1_REG(1'b0),
        .PIPE_REG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0),
        .MULT_RESET_MODE("SYNC")
    ) dsp (
        .A(a36), .B(b36), .ASIGN(sgn), .BSIGN(sgn),
        .CE(1'b1), .CLK(1'b0), .RESET(1'b0),
        .DOUT(dout)
    );

    assign p = dout[63:0];
`endif
endmodule
