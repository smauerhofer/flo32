// stackregs.v: the stack and frame registers of the flo32 processor, in stage 3
// (execute).
//
//   PSP   parameter stack pointer      (two of them: bank 0, the program's, and
//   RSP   return stack pointer         bank 1, the interrupts': iPSP, iRSP)
//   FP    frame pointer                (one)
//   LSP   Lisp stack pointer           (one: the interrupts never use it)
//
// bank says which PSP and RSP an instruction works on (execute: the I flag, an
// interrupt being entered, and the i-names, see execute.v). psp, rsp are bank I's (the
// ones in use, for the stack check), psp_o, rsp_o the other bank's.
//
// They are reached by special opcodes only. They live in execute, so a stack
// instruction works out its memory address and steps its pointer in the same tick:
// the next instruction in execute already sees the new pointer, with no forwarding.
//
// ---------------------------------------------------------------- the stacks
// A stack grows down, 4 bytes (one word) at a time, and its pointer points to the
// next free word:
//
//   push   store at ptr,     then ptr = ptr - 4      (post-decrement)
//   pop    ptr = ptr + 4,    then load from ptr      (pre-increment)
//
// ---------------------------------------------------------------- the operations
// sel picks the register: 000 = PSP, 001 = RSP, 010 = FP, 100 = LSP (011 and the
// others = none: no change, value and addr read as 0 + offset). op says what to do
// with it:
//
//   op    name   addr (to memory access)   the register at the edge
//   000   BASE   ptr + offset              unchanged      load/store with an offset
//   001   PUSH   ptr                       ptr - 4
//   010   POP    ptr + 4                   ptr + 4
//   011   SET    -                         w_data         e.g. FP = RSP, PSP = rN
//   100   ADD    ptr + offset              ptr + offset   reserve / free stack space
//   101   ENTER  RSP                       RSP = RSP - 4 - offset, FP = RSP - 4
//   110   LEAVE  FP + 4                    RSP = FP + 4, FP = w_data
//   others: as BASE
//
// ENTER and LEAVE make and drop a stack frame on the return stack (the opcodes ENTER,
// ENTER2, ENTER3, LEAVE). They work on RSP and FP whatever sel is, and write both in
// the same tick: ENTER stores R at RSP (a push) and sets FP to the new RSP, then
// reserves offset bytes below it (decode gives 4 * the instruction's n words); LEAVE loads R from FP + 4 (a pop) and sets FP to
// w_data (the old R). value is still the register sel picks.
//
// offset is the signed offset, already sign-extended by decode. value is the selected
// register as it is now, to move it into a register or to SET another one from it.
// The register only changes when en is 1 (a valid instruction in execute that is not
// stalled and not thrown away).
//
// ---------------------------------------------------------------- timing
// en comes late in the tick: it waits for stage 4's stall (the cache's hit), the stack
// check and a refused INTR. So en is only the enable of the registers: every value a
// register can take is worked out from registers alone (op, sel, bank, offset,
// w_data, the pointers), in parallel with en, and en picks nothing. Each sum has its
// own adder ((* keep *)): shared between the writes, yosys put the conditions, en
// with them, in front of the adders, and stall -> en -> adders -> FP was the
// processor's critical path (22.4 ns, 44.7 MHz).
//
// ---------------------------------------------------------------- reset
// reset does not change them: the program sets them before it uses them. They are 0
// after loading the FPGA.

module stackregs (
    input  wire        clk,
    input  wire        en,             // 1: the instruction in execute takes effect

    input  wire [2:0]  sel,            // 000 = PSP, 001 = RSP, 010 = FP, 100 = LSP
    input  wire        bank,           // the PSP and RSP of this instruction: 0 or 1
    input  wire        cur,            // the bank in use (I): psp, rsp
    input  wire [2:0]  op,             // BASE, PUSH, POP, SET, ADD
    input  wire [31:0] offset,         // signed, for BASE and ADD
    input  wire [31:0] w_data,         // for SET

    output wire [31:0] value,          // the selected register
    output reg  [31:0] addr,           // the memory address for memory access

    // always readable
    output wire [31:0] psp,            // bank cur
    output wire [31:0] rsp,
    output wire [31:0] fp,
    output wire [31:0] lsp,
    output wire [31:0] psp_o,          // the other bank
    output wire [31:0] rsp_o
);
    localparam [2:0] BASE = 3'd0, PUSH = 3'd1, POP = 3'd2, SET = 3'd3, ADD = 3'd4,
                     ENTER = 3'd5, LEAVE = 3'd6;

    // the six registers: 0 = PSP, 1 = RSP, 2 = FP, 3 = iPSP, 4 = iRSP, 5 = LSP (one
    // register each, so each has its own enable); 7: none
    reg [31:0] p0, p1, p2, p3, p4, p5;
    initial begin p0 = 32'h0; p1 = 32'h0; p2 = 32'h0; p3 = 32'h0; p4 = 32'h0; p5 = 32'h0; end


    wire [2:0] i_p = bank ? 3'd3 : 3'd0;        // PSP of the bank
    wire [2:0] i_r = bank ? 3'd4 : 3'd1;        // RSP of the bank
    wire [2:0] i_s = (sel == 3'b000) ? i_p : (sel == 3'b001) ? i_r :
                     (sel == 3'b010) ? 3'd2 : (sel == 3'b100) ? 3'd5 : 3'd7;

    assign psp   = cur ? p3 : p0;
    assign rsp   = cur ? p4 : p1;
    assign psp_o = cur ? p0 : p3;
    assign rsp_o = cur ? p1 : p4;
    assign fp    = p2;
    assign lsp   = p5;
    // the register an index names (a plain multiplexer, no function: a function that
    // reads p0 .. p4 is not re-evaluated by iverilog when they change)
    wire [31:0] s_val = (i_s == 3'd0) ? p0 : (i_s == 3'd1) ? p1 : (i_s == 3'd2) ? p2 :
                        (i_s == 3'd3) ? p3 : (i_s == 3'd4) ? p4 : p5;
    wire [31:0] r_val = bank ? p4 : p1;                     // RSP of the bank
    assign value = (i_s == 3'd7) ? 32'h0 : s_val;

    // ================================================================ the sums
    // each its own adder, from registers only (see timing)
    (* keep *) wire [31:0] v_dec  = value - 32'd4;          // PUSH
    (* keep *) wire [31:0] v_inc  = value + 32'd4;          // POP
    (* keep *) wire [31:0] v_off  = value + offset;         // BASE, SET, ADD
    (* keep *) wire [31:0] r_dec  = r_val - 32'd4;          // ENTER: the push of R
    (* keep *) wire [31:0] r_ent  = r_dec - offset;         // ENTER: then the frame
    (* keep *) wire [31:0] f_inc  = p2 + 32'd4;             // LEAVE: FP + 4

    wire frame = (op == ENTER) | (op == LEAVE);

    // the memory address
    always @*
        case (op)
            PUSH:    addr = value;
            POP:     addr = v_inc;
            ENTER:   addr = r_val;
            LEAVE:   addr = f_inc;
            default: addr = v_off;                          // BASE, SET, ADD
        endcase

    // the new value of the register sel picks (not ENTER, LEAVE)
    reg [31:0] next;
    always @*
        case (op)
            PUSH:    next = v_dec;
            POP:     next = v_inc;
            SET:     next = w_data;
            ADD:     next = v_off;
            default: next = value;
        endcase

    // the new values: RSP of the bank (ENTER, LEAVE), FP (ENTER, LEAVE), any other
    wire [31:0] r_next = (op == ENTER) ? r_ent : f_inc;    // RSP = RSP - 4 - n / FP + 4
    wire [31:0] f_next = (op == ENTER) ? r_dec : w_data;   // FP  = RSP - 4    / the old R

    // which registers the instruction writes: from op, sel and bank only
    wire       w_any = !frame & (i_s != 3'd7);
    wire [5:0] we;
    assign we[0] = w_any & (i_s == 3'd0);
    assign we[1] = (frame & (i_r == 3'd1)) | (w_any & (i_s == 3'd1));
    assign we[2] =  frame                  | (w_any & (i_s == 3'd2));
    assign we[3] = w_any & (i_s == 3'd3);
    assign we[4] = (frame & (i_r == 3'd4)) | (w_any & (i_s == 3'd4));
    assign we[5] = w_any & (i_s == 3'd5);

    // en only enables: the value is already there
    always @(posedge clk) begin
        if (en & we[0]) p0 <= next;
        if (en & we[1]) p1 <= frame ? r_next : next;
        if (en & we[2]) p2 <= frame ? f_next : next;
        if (en & we[3]) p3 <= next;
        if (en & we[4]) p4 <= frame ? r_next : next;
        if (en & we[5]) p5 <= next;
    end
endmodule
