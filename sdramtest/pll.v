// pll.v: the test's two clocks, from the board's 27 MHz, by one rPLL:
//
//   fclk   MHZ: the controller, the tester, everything
//   sclk   the same frequency, phase / 16 of a period later: the SDRAM's clock
//
// The phase is set while running (DYN_DA_EN), through PSDA, the place of the rising
// edge; DUTYDA is the place of the falling edge, always half a period later. FDLY =
// 1111 is the fine delay's zero (Gowin UG286, the rPLL's delay table for this chip).
//
// At 126 MHz this is the rPLL of ../computer/pll.v, whose CLKOUTP is still unused. A
// phase found here is there PSDA_SEL (the phase in binary, a string) with DYN_DA_EN
// left out.
module pll #(
    parameter MHZ = 126                 // 126, 108 or 84
) (
    input  wire       clk,              // the board's 27 MHz
    input  wire [3:0] phase,
    output wire       fclk,
    output wire       sclk,
    output wire       locked
);
    //  126 = 27 / 3 * 14, the oscillator at 504 MHz
    //  108 = 27 * 4,      the oscillator at 864 MHz
    //   84 = 27 / 9 * 28, the oscillator at 672 MHz
    rPLL #(
        .FCLKIN    ("27"),
        .IDIV_SEL  (MHZ == 126 ? 2  : MHZ == 108 ? 0 : 8),
        .FBDIV_SEL (MHZ == 126 ? 13 : MHZ == 108 ? 3 : 27),
        .ODIV_SEL  (MHZ == 126 ? 4  : 8),
        .DYN_DA_EN ("true")
    ) multiply (
        .CLKIN    (clk),
        .CLKOUT   (fclk),
        .CLKOUTP  (sclk),
        .CLKOUTD  (),
        .CLKOUTD3 (),
        .LOCK     (locked),
        .RESET    (1'b0),
        .RESET_P  (1'b0),
        .CLKFB    (1'b0),
        .FBDSEL   (6'b000000),
        .IDSEL    (6'b000000),
        .ODSEL    (6'b000000),
        .PSDA     (phase),
        .DUTYDA   ({~phase[3], phase[2:0]}),    // phase + 8
        .FDLY     (4'b1111)
    );
endmodule
