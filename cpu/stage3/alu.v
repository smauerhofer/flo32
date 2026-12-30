// alu.v: the ALU of the flo32 processor, in stage 3 (execute).
//
//   Two 32-bit inputs, a and b, a carry in, two 32-bit outputs, y and y2, and four
//   flags out. No clock: the flags register is flags.v.
//
// ---------------------------------------------------------------- the flags
//   bit 0  C  carry       add: the carry out; subtract: 1 = no borrow (as the 6502);
//                         shift: the last bit shifted out
//   bit 1  Z  zero        the result is 0 (MUL, SMUL: all 64 bits)
//   bit 2  N  negative    bit 31 of the result (MUL, SMUL: bit 63)
//   bit 3  V  overflow    add/subtract: signed overflow; AND, OR, XOR, NOT: bit 30
//                         of the result (as the 6502's BIT gives bit 6); ASL: 2 * a
//                         overflows; LSL: a << n overflows (signed), i.e. the top
//                         n + 1 bits of a are not all equal; all other ops: 0
//
// ---------------------------------------------------------------- two b inputs, two results
// b feeds the adder (ADD .. SBC, RSB, RSC, CSUB, TADD, TSUB), the logic ops (AND, OR,
// XOR): it can be a register of stage 3 (execute's s3). bo is the plain operand B: it
// feeds the shifter (the amount), the multiplier and TTAG, which never take a register
// of stage 3. So the long path from the registers of stage 3 does not go through them
// (timing). DIVS and MULS use the adder (on b) since 2026-12-15: for them decode never
// puts a stage 3 value or d_imm on b, so b = bo (proved on decoder.v with yosys sat).
//
// x2_data (the second write) takes ya only: its ops are all adder or logic ops.
//
// ya is y for the adder and the logic ops only (for others: the adder's sum), and
// flags_a the flags of the adder alone: what the writes of the registers of stage 3,
// the jumps and the addresses need, without the long ops behind them. flags_s are the
// flags of ya for all of those ops (the adder's, or for AND, OR, XOR: V = bit 30, C =
// cin): for those ops they are the same as y and flags, a few levels of logic sooner.
//
// When an op does not set C (logic ops, a shift by 0), C out is the carry in. So with
// cin = the C flag, C stays as it is even if the op's flags mask updates it.
//
// ---------------------------------------------------------------- the ops
//   op     name    y                               y2       C out
//   00000  ADD     a + b                           0        carry
//   00001  ADC     a + b + cin                     0        carry
//   00010  SUB     a - b                           0        no borrow
//   00011  SBC     a - b - (1 - cin)               0        no borrow
//   00100  AND     a & b                           0        cin
//   00101  OR      a | b                           0        cin
//   00110  XOR     a ^ b                           0        cin
//   00111  NOT     ~a                              0        cin
//   01000  LSL     a << b[4:0]                     0        last bit out (cin if 0)
//   01001  LSR     a >> b[4:0]                     0        last bit out (cin if 0)
//   01010  ASR     a >> b[4:0], sign kept          0        last bit out (cin if 0)
//   01011  ROR     a rotated right by b[4:0]       0        bit 31 of y (cin if 0)
//   01100 .. 10000  free (were LSL64 .. ROR64, the 64-bit shifts by one: decode
//          never made them; dropped 2026-12-15. They give the adder's sum now.)
//   10001  CSUB    a - b if that needs no borrow,  0        1 = taken (no borrow),
//                  else a (unchanged)                       0 = not taken
//   10010  DIVS    r = {cin, a} (33 bits);         {0, q}   bit 31 of d, the bit
//                  q = (r >= b);                            shifted out
//                  d = q ? r - b : r[31:0];
//                  y = {d[30:0], 0}: d shifted left
//   10011  MUL     a * b, low word                 high     cin
//                  (unsigned, 64 bits)             word
//   10100  SMUL    a * b, low word                 high     cin
//                  (signed, 64 bits)               word
//   10101  ASL     a << 1, bit 31 kept:            0        a[30], the bit pushed
//                  {a[31], a[29:0], 0}                      out
//   10110  ROL     a rotated left by b[4:0]        0        bit 0 of y (cin if 0)
//   10111  ROLC    {a[30:0], cin}: rotate left     0        a[31]
//                  through the carry (33 bits)
//   11000  RORC    {cin, a[31:1]}: rotate right    0        a[0]
//                  through the carry (33 bits)
//   11001  MULS    w = a + (cin ? b : 0), 33 bits; {0, w[0]} cin
//                  y = w[32:1]: w shifted right
//   11010  RSB     b - a                           0        no borrow
//   11011  RSC     b - a - (1 - cin)               0        no borrow
//   11100  TADD    a + b (tagged, for LISP)        0        carry
//   11101  TSUB    a - b (tagged)                  0        no borrow
//   11110  TTAG    (a ^ b) & (b >> 8), low 8 bits  0        cin
//   11111  HIB     {b[31:24], a[23:0]}: the top    0        cin
//                  byte from b (LITH)
//  100000  CLZ     the number of leading 0 bits    0        cin
//                  of a (32 when a = 0)
//  100001  PCNT    the number of 1 bits in a       0        cin
//  100010  RBIT    a with its bits reversed        0        cin
//                  (bit 0 <-> bit 31)
//  100011 .. 100110  free; 100010 .. 100110: ABS, MIN, MAX, MINU, MAXU were here until 2026-12-12; they
//                  are now two steps of the sequencer, a compare and a select in
//                  execute (as flo64: ../stage2/decoder.v, execute.v RES_SEL, RES_ABS),
//                  which saves the ALU their compare-and-select and negate logic
//   others: as ADD
//
// RSB and RSC are SUB and SBC with a and b the other way round: the adder inverts a
// instead of b (b - a = ~a + b + 1). SUBR and SBCR use them when the register, not T, is the destination
// (register = register - T), because a register of stage 3 (PSP, RSP, FP, TMPL,
// TMPH) can only come in on b. Their flags are those of SUB and SBC on (b, a).
//
// TADD and TSUB are ADD and SUB for LISP fixnums, whose low 2 bits are 00 (as
// SPARC's TADDcc, TSUBcc): V = 1 when the add / subtract overflows, or when the low
// 2 bits of a or b are not 00 (one of them is not a fixnum). So one branch on V
// takes both cases to the slow path. C, Z, N as ADD and SUB.
//
// HIB puts the top byte of bo over a's (LITH: T[31:24] = a constant); bo, as it is
// always a constant. Z and N are those of y, C is cin, V is 0 (LITH sets no flags).
//
// TTAG tests a tag: b[15:8] is a mask, b[7:0] a value; y = (a ^ value) & mask, on the
// low 8 bits (0 above), so Z = 1 exactly when (a & mask) == value. N = 0, V = 0, C =
// cin.
//
// MULS is one step of a 32 x 32 multiply (shift and add): a = T (the high word so
// far), b = S (the multiplicand), cin = TMPL[0] (the multiplier bit: add or not). The
// add's carry comes into bit 31 of y; w[0], the bit shifted out, goes into bit 31 of
// TMPL as TMPL shifts right (tmplh.v). Z and N are those of y, V is 0.
//
// ASL is 2* for signed numbers: the sign stays. V = 1 if 2 * a does not fit in 32
// bits (signed), i.e. a[31] != a[30]; Z, N are those of y.
//
// MUL and SMUL use the on-chip multiplier (mul.v). Their Z and N are those of the
// 64-bit product (Z: all 64 bits 0, N: bit 63), C is cin, V is 0.
//
// DIVS is one step of a 64 / 32 division: first the conditional subtract, then the
// shift. a = T (the remainder so far), b = S (the divisor), cin = the C flag (the bit
// the step before shifted out of T, so r has 33 bits and no bit is lost). y2[0] = q is
// the quotient bit; it goes into TMPL at the bottom as TMPL shifts left, and the bit
// coming out of TMPL goes into bit 0 of y (both in stage 3: tmplh.v). Z and N are
// those of y, V is 0.
//
// CSUB is the step of a division (restoring division): subtract when it fits. Its Z
// and N are those of y (what is kept); V is the overflow of the subtraction when it
// is taken, 0 when not.
//
// CLZ and PCNT work on a alone. CLZ counts the 0 bits above the highest 1 (32 for 0),
// PCNT the 1 bits, RBIT (2026-12-30) reverses the bits: only wires. Z and N are those
// of y, C is cin, V is 0. (ABS and MIN .. MAXU: see the ops, 34 .. 38.)

module alu (
    input  wire [5:0]  op,
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [31:0] bo,             // operand B: for the shifter, divider, multipliers, TTAG
    input  wire        cin,
    output reg  [31:0] y,
    output reg  [31:0] y2,
    output wire [3:0]  flags,          // {V, N, Z, C}
    output reg  [31:0] ya,             // y of the adder and logic ops only
    output wire [3:0]  flags_a,        // the flags of the adder: {V, N, Z, C}
    output wire [3:0]  flags_s         // the flags of ya (adder and logic ops)
);
    localparam [5:0] ADD = 6'd0,  ADC = 6'd1,  SUB = 6'd2,  SBC = 6'd3,
                     AND = 6'd4,  OR  = 6'd5,  XOR = 6'd6,  NOT = 6'd7,
                     LSL = 6'd8,  LSR = 6'd9,  ASR = 6'd10, ROR = 6'd11,
                     LSL64 = 6'd12, LSR64 = 6'd13, ASR64 = 6'd14,
                     ROL64 = 6'd15, ROR64 = 6'd16, CSUB = 6'd17, DIVS = 6'd18,
                     MUL = 6'd19, SMUL = 6'd20, ASL = 6'd21,
                     ROL = 6'd22, ROLC = 6'd23, RORC = 6'd24, MULS = 6'd25,
                     RSB = 6'd26, RSC = 6'd27, TADD = 6'd28, TSUB = 6'd29, TTAG = 6'd30, HIB = 6'd31,
                     CLZ = 6'd32, PCNT = 6'd33, RBIT = 6'd34;     // 35 .. 38: free

    // ---- the adder: a' + b' + c', for add and subtract. a - b = a + ~b + 1 inverts b;
    // the reverse subtract b - a = ~a + b + 1 (RSB, RSC) inverts a instead.
    wire        rev   = (op == RSB) | (op == RSC);
    // DIVS and MULS use this adder too (2026-12-15, were their own 34- and 33-bit
    // adders): DIVS a - b, MULS a + (cin ? b : 0). Both take b = bo (decode never puts
    // a stage 3 value or d_imm on b for them; proved on decoder.v).
    wire        muls  = (op == MULS);
    wire        sub   = (op == SUB) | (op == SBC) | (op == CSUB) | (op == TSUB) | (op == DIVS);
    wire [31:0] a_in  = rev ? ~a : a;
    wire [31:0] b_in  = sub ? ~b : (muls & !cin) ? 32'h0 : b;
    wire        c_in  = (op == ADC) | (op == SBC) | (op == RSC) ? cin : sub | rev;
    wire [32:0] sum   = {1'b0, a_in} + {1'b0, b_in} + {32'h0, c_in};
    wire        ovf   = (a_in[31] == b_in[31]) & (sum[31] != a_in[31]);

    // ---- the multiply step: add b if cin, then shift right (33 bits)

    // ---- the multiplier: the on-chip one
    wire [63:0] prod;
    mul multiplier (.a(a), .b(bo), .sgn(op == SMUL), .p(prod));

    // ---- the division step: 33 bits {cin, a} minus b if it fits, then shifted
    // {cin, a} - b fits (no borrow) when cin is 1 or a >= b (the adder's carry)
    wire        div_q = cin | sum[32];
    wire [31:0] div_k = div_q ? sum[31:0] : a;                // what is kept

    // ---- the 32-bit shifts by n = bo[4:0], on a multiplier of the chip (2026-12-15;
    // before, a funnel of five stages of muxes and two bit reversals: about 280 LUTs
    // with LSL's V). A shift is a multiply by a power of two, p = a * 2^k (shmul in
    // mul.v, a second MULT36X36):
    //   LSL, ROL      k = n:       p[31:0] = a << n,  p[63:32] = a >> (32 - n)
    //   LSR, ASR, ROR k = 32 - n:  p[63:32] = a >> n, p[31:0] = a << (32 - n)
    // so LSL takes the low word, LSR and ASR the high one, ROL and ROR both, ORed. ASR
    // (and LSL, for its V) multiply signed: the high word is then filled with a's sign.
    // k is 0 .. 31 (b = 2^k fits in 32 bits): a shift right by 0 (k would be 32) is
    // not multiplied, it is a itself (g_a below), as every shift by 0 is.
    //   C, the last bit out: LSL p[32] (a[32 - n]); LSR, ASR p[31] (a[n - 1]); ROR bit
    //   31 of y, ROL bit 0 of y. By 0: cin.
    //   LSL's V: a << n overflows (signed) when the top n + 1 bits of a are not all
    //   equal: then the signed product's bits 63 .. 31 are not all equal (a sign).
    wire [4:0]  n     = bo[4:0];
    wire        left  = (op == LSL) | (op == ROL);
    wire        sh_r  = (op == LSR) | (op == ASR) | (op == ROR);
    wire        n0    = (n == 5'd0);
    wire [4:0]  k     = left ? n : 5'd0 - n;              // 32 - n, for n = 1 .. 31
    wire [31:0] pow2  = 32'd1 << k;
    wire [63:0] shp;
    shmul shifter (.a(a), .b(pow2), .sgn((op == ASR) | (op == LSL)), .p(shp));
    wire        sh_lo = (op == LSL) | (op == ROL) | (op == ROR);  // takes the low word
    wire        sh_hi = (op == ROL) | sh_r;                       // takes the high word
    wire [31:0] sh_y  = ({32{sh_lo}} & shp[31:0]) | ({32{sh_hi}} & shp[63:32]);
    wire        sh_c  = (op == LSL) ? shp[32] :
                        (op == ROR) ? sh_y[31] :
                        (op == ROL) ? sh_y[0]  : shp[31];       // LSR, ASR
    wire        lsl_v = !(&shp[63:31] | ~|shp[63:31]);

    // ---- CLZ, PCNT. As trees, 5 levels deep (a loop over the 32 bits
    // would make a chain of 32: the long result path of the ALU)
    //
    // CLZ: each half says whether it is all 0s and how many 0s lead it; the upper half
    // wins unless it is all 0s, then it is its width + the lower half's count.
    wire [15:0] z1;  wire [15:0] c1;                     // 16 x 2 bits: 0 .. 1 (+ all 0)
    wire [7:0]  z2;  wire [15:0] c2;                     //  8 x 4 bits: 0 .. 3
    wire [3:0]  z3;  wire [11:0] c3;                     //  4 x 8 bits: 0 .. 7
    wire [1:0]  z4;  wire [7:0]  c4;                     //  2 x 16 bits: 0 .. 15
    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : clz1
            assign z1[g] = !(a[2*g+1] | a[2*g]);
            assign c1[g] = !a[2*g+1];                     // 1 when the upper bit is 0
        end
        for (g = 0; g < 8; g = g + 1) begin : clz2
            assign z2[g] = z1[2*g+1] & z1[2*g];
            assign c2[2*g +: 2] = z1[2*g+1] ? {1'b1, c1[2*g]} : {1'b0, c1[2*g+1]};
        end
        for (g = 0; g < 4; g = g + 1) begin : clz3
            assign z3[g] = z2[2*g+1] & z2[2*g];
            assign c3[3*g +: 3] = z2[2*g+1] ? {1'b1, c2[4*g +: 2]} : {1'b0, c2[4*g+2 +: 2]};
        end
        for (g = 0; g < 2; g = g + 1) begin : clz4
            assign z4[g] = z3[2*g+1] & z3[2*g];
            assign c4[4*g +: 4] = z3[2*g+1] ? {1'b1, c3[6*g +: 3]} : {1'b0, c3[6*g+3 +: 3]};
        end
    endgenerate
    wire [5:0]  clz_n = (z4[1] & z4[0]) ? 6'd32 :
                        z4[1] ? {2'b01, c4[3:0]} : {2'b00, c4[7:4]};

    // PCNT: pairs, then sums of 2, 4, 8, 16 bits
    wire [31:0] p1;  wire [23:0] p2;  wire [15:0] p3;  wire [9:0] p4;
    generate
        for (g = 0; g < 16; g = g + 1) begin : pc1
            assign p1[2*g +: 2] = {1'b0, a[2*g]} + {1'b0, a[2*g+1]};                  // 0 .. 2
        end
        for (g = 0; g < 8; g = g + 1) begin : pc2
            assign p2[3*g +: 3] = {1'b0, p1[4*g +: 2]} + {1'b0, p1[4*g+2 +: 2]};       // 0 .. 4
        end
        for (g = 0; g < 4; g = g + 1) begin : pc3
            assign p3[4*g +: 4] = {1'b0, p2[6*g +: 3]} + {1'b0, p2[6*g+3 +: 3]};       // 0 .. 8
        end
        for (g = 0; g < 2; g = g + 1) begin : pc4
            assign p4[5*g +: 5] = {1'b0, p3[8*g +: 4]} + {1'b0, p3[8*g+4 +: 4]};       // 0 .. 16
        end
    endgenerate
    wire [5:0]  pcnt_n = {1'b0, p4[4:0]} + {1'b0, p4[9:5]};                            // 0 .. 32

    // The result in two parts: y_old for the ops 0 .. 31, y_new for CLZ, PCNT, RBIT (op[5]),
    // put together at the end. The flags of the new ops are worked out from their inputs
    // (flags_new), not from y: so they stay off the path through all the ops' results
    // into Z and N, the long path into the flags register.
    // The result y_old is an AND-OR of a few shared sources (2026-12-15, to save LUTs;
    // before, a case of 20 items over the opcode): the adder's sum; the logic ops in
    // one LUT a bit (op[1:0]: AND, OR, XOR, NOT); the shifter; a itself (CSUB not
    // taken, HIB's low 24 bits); one source shifted left by one (ROLC, ASL, DIVS) and
    // one shifted right by one (RORC, MULS); the product; HIB's top byte; TTAG.
    // C, V and y2 stay a case as before.
    wire g_sum   = (op <= SBC) | (op == RSB) | (op == RSC) | (op == TADD) | (op == TSUB)
                 | ((op >= 6'd12) & (op <= 6'd16)) | ((op == CSUB) & sum[32]);
    wire g_logic = (op >= AND) & (op <= NOT);
    wire g_sh    = ((op >= LSL) & (op <= ROR) | (op == ROL)) & !(sh_r & n0);
    wire g_a     = (op == CSUB) & !sum[32] | (sh_r & n0);       // a right shift by 0: a
    wire g_sl    = (op == ROLC) | (op == ASL) | (op == DIVS);
    wire g_sr    = (op == RORC) | muls;
    wire g_mul   = (op == MUL) | (op == SMUL);
    wire g_hib   = (op == HIB);
    wire g_ttag  = (op == TTAG);

    reg  [31:0] logic_y;
    always @*
        case (op[1:0])
            2'd0: logic_y = a & b;   2'd1: logic_y = a | b;
            2'd2: logic_y = a ^ b;   default: logic_y = ~a;
        endcase
    wire [31:0] sl_src = ((op == DIVS) & div_q) ? sum[31:0] : a;     // DIVS: div_k
    wire [31:0] sl_y   = {(op == ASL) ? a[31] : sl_src[30], sl_src[29:0], (op == ROLC) & cin};
    wire [31:0] sr_y   = muls ? sum[32:1] : {cin, a[31:1]};

    wire [31:0] y_old = ({32{g_sum}}   & sum[31:0])
                      | ({32{g_logic}} & logic_y)
                      | ({32{g_sh}}    & sh_y)
                      | ({32{g_a}}     & a)
                      | ({32{g_hib}}   & {bo[31:24], a[23:0]})
                      | ({32{g_sl}}    & sl_y)
                      | ({32{g_sr}}    & sr_y)
                      | ({32{g_mul}}   & prod[31:0])
                      | ({32{g_ttag}}  & {24'h0, (a[7:0] ^ bo[7:0]) & bo[15:8]});

    wire [31:0] rev_a;                                   // RBIT
    generate
        for (g = 0; g < 32; g = g + 1) begin : rbit1
            assign rev_a[g] = a[31-g];
        end
    endgenerate

    reg [31:0] y_new;
    reg c, v;
    always @* begin
        y2 = 32'h0; c = cin; v = 1'b0;
        case (op)
        ADD, ADC, SUB, SBC, RSB, RSC: begin c = sum[32]; v = ovf; end
        AND, OR, XOR, NOT: v = logic_y[30];
        LSL, LSR, ASR, ROR, ROL:
               begin if (n != 0) c = sh_c; v = (op == LSL) & lsl_v; end
        ROLC:  c = a[31];
        RORC:  c = a[0];
        MULS:  y2 = {31'h0, sum[0]};
        CSUB:  begin c = sum[32]; v = c & ovf; end
        DIVS:  begin y2 = {31'h0, div_q}; c = div_k[31]; end
        MUL, SMUL: y2 = prod[63:32];
        ASL:   begin c = a[30]; v = a[31] ^ a[30]; end
        TADD, TSUB: begin c = sum[32]; v = ovf | (|{a[1:0], b[1:0]}); end
        TTAG, HIB: ;
        default: begin c = sum[32]; v = ovf; end
        endcase
    end

    // the new ops and their flags {V, N, Z}: Z and N of the result, from the inputs
    wire        a_zero = (a == 32'h0);
    reg  [2:0]  f_new;
    always @*
        if (op[1])     begin y_new = rev_a;           f_new = {1'b0, a[0], a_zero}; end // RBIT
        else if (op == CLZ) begin y_new = {26'h0, clz_n};  f_new = {2'b00, a[31]};  end   // 0 only for a 1 on top
        else           begin y_new = {26'h0, pcnt_n}; f_new = {2'b00, a_zero}; end   // PCNT

    always @* y = op[5] ? y_new : y_old;

    wire wide = (op == MUL) | (op == SMUL);
    wire z    = wide ? ({y2, y_old} == 64'h0) : (y_old == 32'h0);
    wire neg  = wide ? y2[31] : y_old[31];

    assign flags = op[5] ? {f_new, cin} : {v, neg, z, c};

    // the short result: the adder and the logic ops
    always @*
        case (op)
            AND, OR, XOR: ya = logic_y;
            default:      ya = sum[31:0];
        endcase
    assign flags_a = {ovf, sum[31], sum[31:0] == 32'h0, sum[32]};
    wire   logic_op = (op == AND) | (op == OR) | (op == XOR);
    assign flags_s = logic_op ? {ya[30], ya[31], ya == 32'h0, cin} : flags_a;
endmodule
