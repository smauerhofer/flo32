// minmax_tb.v: a test of ABS, MIN2 .. MAXU2 and MIN3 .. MAXU3, which became two steps
// of the sequencer on 2026-12-12 (a compare, then a select in execute), through the
// whole pipeline: fetch, decode, execute, memory access and writeback, on a program
// (minmax.s, assembled by hand into minmax.hex): signed and unsigned, a tie, the edges,
// and a chain where each result goes straight into the next op.
//
//   make test-minmax
//
// At the end the test bench checks the registers.
// The code memory answers after 1 to 8 ticks, the data memory after 1 to 4.
// (The harness is lith_tb.v's.)

`timescale 1ns/1ps
module minmax_tb;
    reg clk = 0;
    always #18.5 clk = ~clk;

    reg [7:0] cmem [0:1023];
    integer   seed = 3, i;

    reg reset = 1;

    // ---- stage 1
    wire         f_valid, f_inject, f_pred;
    wire [31:0]  f_pc, f_instr, f_next_instr;
    wire         f_load;
    wire [2:0]   f_len;
    wire         line_sel;
    wire [31:4]  line_addr;
    reg  [127:0] line_data = 0;
    reg          line_ready = 0;
    wire [31:0]  pc;
    wire         stall, redirect, redirect_exc;
    wire [31:0]  redirect_pc;
    wire [7:0]   redirect_exc_n;

    fetch #(.RESET_PC(32'h0)) fe (
        .clk(clk), .reset(reset),
        .redirect(redirect), .redirect_pc(redirect_pc),
        .redirect_exc(redirect_exc), .redirect_exc_n(redirect_exc_n),
        .snoop_we(1'b0), .snoop_line(28'h0),       // no stores into code here
        .irq_pending(1'b0), .irq_num(8'h0),
        .stall(stall), .f_valid(f_valid), .f_pc(f_pc), .f_instr(f_instr), .f_len(f_len),
        .f_inject(f_inject), .f_pred(f_pred), .f_next_instr(f_next_instr), .f_load(f_load),
        .line_sel(line_sel), .line_addr(line_addr), .line_data(line_data),
        .line_ready(line_ready), .pc(pc)
    );

    integer cwait = -1;
    always @(posedge clk) begin
        line_ready <= 0;
        if (line_sel && !line_ready) begin
            if (cwait < 0) cwait = $random(seed) & 7;
            if (cwait == 0) begin
                for (i = 0; i < 16; i = i + 1)
                    line_data[8*i +: 8] <= cmem[{line_addr[9:4], 4'h0} + i];
                line_ready <= 1; cwait = -1;
            end else cwait = cwait - 1;
        end
    end

    // ---- stage 2
    wire        advance, ex_redirect;
    wire [31:0] ex_redirect_pc;
    wire        ex_redirect_exc;
    wire [7:0]  ex_redirect_exc_n;
    wire        w_en, w2_en;
    wire [5:0]  w_sel;
    wire [1:0]  w2_sel;
    wire [31:0] w_data, w2_data;

    wire        d_valid, d_a_use, d_b_use;
    wire [5:0]  d_a_sel, d_b_sel, d_rd;
    wire [31:0] d_a_data, d_b_data;
    wire [5:0]  d_alu_op;  wire [1:0] d_cin;  wire [3:0] d_fmask;
    wire        d_a_tmpl, d_b_s3;  wire [3:0] d_s3;  wire [3:0] d_res;
    wire        d_b_imm;  wire [31:0] d_imm;
    wire        d_wen, d_x2_wen;  wire [1:0] d_x2_sel, d_x2;
    wire        d_load, d_store, d_signed, d_wdata, d_addr;  wire [1:0] d_size;
    wire [1:0]  d_sp_sel;  wire [2:0] d_sp_op;
    wire        d_tmp_we, d_tmp_src, d_tl_we, d_th_we, d_th_y2, d_tl_shl, d_tl_shr, d_st_we;
    wire        d_jump, d_tgt;  wire [3:0] d_cond;
    wire        d_trap, d_hl_we, d_loop, d_pred;
    wire        d_vec, d_hw, d_vec_we;  wire [1:0] d_ie;  wire d_rti, d_ralt, d_walt;
    wire [3:0]  d_lim_we;  wire [1:0] d_chk;  wire d_wait;  wire [31:0] d_pc;
    wire [31:0] t, s, r, l;

    decode dec (
        .clk(clk), .reset(reset),
        .f_valid(f_valid), .f_pc(f_pc), .f_instr(f_instr), .f_len(f_len), .stall(stall),
        .f_inject(f_inject), .f_pred(f_pred),
        .f_next_instr(f_next_instr), .f_load(f_load),
        .advance(advance), .ex_redirect(ex_redirect), .ex_redirect_pc(ex_redirect_pc),
        .ex_redirect_exc(ex_redirect_exc), .ex_redirect_exc_n(ex_redirect_exc_n),
        .redirect(redirect), .redirect_pc(redirect_pc),
        .redirect_exc(redirect_exc), .redirect_exc_n(redirect_exc_n),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data),
        .d_valid(d_valid), .d_a_use(d_a_use), .d_a_sel(d_a_sel), .d_a_data(d_a_data),
        .d_b_use(d_b_use), .d_b_sel(d_b_sel), .d_b_data(d_b_data),
        .d_alu_op(d_alu_op), .d_cin(d_cin), .d_fmask(d_fmask), .d_a_tmpl(d_a_tmpl),
        .d_b_s3(d_b_s3), .d_b_imm(d_b_imm), .d_imm(d_imm), .d_s3(d_s3), .d_res(d_res), .d_wen(d_wen), .d_rd(d_rd),
        .d_x2_wen(d_x2_wen), .d_x2_sel(d_x2_sel), .d_x2(d_x2),
        .d_load(d_load), .d_store(d_store), .d_size(d_size), .d_signed(d_signed),
        .d_wdata(d_wdata), .d_addr(d_addr), .d_sp_sel(d_sp_sel), .d_sp_op(d_sp_op),
        .d_tmp_we(d_tmp_we), .d_tmp_src(d_tmp_src), .d_tl_we(d_tl_we), .d_th_we(d_th_we),
        .d_th_y2(d_th_y2), .d_tl_shl(d_tl_shl), .d_tl_shr(d_tl_shr), .d_st_we(d_st_we),
        .d_jump(d_jump), .d_cond(d_cond), .d_tgt(d_tgt), .d_trap(d_trap), .d_hl_we(d_hl_we), .d_loop(d_loop), .d_pred(d_pred),
        .d_vec(d_vec), .d_hw(d_hw), .d_ie(d_ie), .d_vec_we(d_vec_we), .d_rti(d_rti), .d_ralt(d_ralt), .d_walt(d_walt),
        .d_lim_we(d_lim_we), .d_chk(d_chk), .d_wait(d_wait), .d_pc(d_pc),
        .t(t), .s(s), .r(r), .l(l)
    );

    // ---- stage 3
    wire        mem_stall;
    wire        x_valid, x_load, x_store, x_signed, x_wen, x2_wen;
    wire [1:0]  x_size, x2_sel;
    wire [31:0] x_addr, x_wdata, x_result, x2_data;
    wire [5:0]  x_rd;
    wire [3:0]  flags_out;
    wire [31:0] psp, rsp, fp, tmpl, tmph, hlim;

    execute #(.VEC_RESET(32'h0000_0000)) ex (
        .clk(clk), .reset(reset),
        .d_valid(d_valid), .d_a_use(d_a_use), .d_a_sel(d_a_sel), .d_a_data(d_a_data),
        .d_b_use(d_b_use), .d_b_sel(d_b_sel), .d_b_data(d_b_data),
        .d_alu_op(d_alu_op), .d_cin(d_cin), .d_fmask(d_fmask), .d_a_tmpl(d_a_tmpl),
        .d_b_s3(d_b_s3), .d_b_imm(d_b_imm), .d_imm(d_imm), .d_s3(d_s3), .d_res(d_res), .d_wen(d_wen), .d_rd(d_rd),
        .d_x2_wen(d_x2_wen), .d_x2_sel(d_x2_sel), .d_x2(d_x2),
        .d_load(d_load), .d_store(d_store), .d_size(d_size), .d_signed(d_signed),
        .d_wdata(d_wdata), .d_addr(d_addr), .d_sp_sel(d_sp_sel), .d_sp_op(d_sp_op),
        .d_tmp_we(d_tmp_we), .d_tmp_src(d_tmp_src), .d_tl_we(d_tl_we), .d_th_we(d_th_we),
        .d_th_y2(d_th_y2), .d_tl_shl(d_tl_shl), .d_tl_shr(d_tl_shr), .d_st_we(d_st_we),
        .d_jump(d_jump), .d_cond(d_cond), .d_tgt(d_tgt), .d_trap(d_trap), .d_hl_we(d_hl_we), .d_loop(d_loop), .d_pred(d_pred),
        .d_vec(d_vec), .d_hw(d_hw), .d_ie(d_ie), .d_vec_we(d_vec_we), .d_rti(d_rti), .d_ralt(d_ralt), .d_walt(d_walt),
        .d_lim_we(d_lim_we), .d_chk(d_chk), .d_wait(d_wait), .d_pc(d_pc),
        .irq(1'b0), .irq_num(8'h0), .irq_live(16'h0),
        .advance(advance), .mem_stall(mem_stall),
        .x_valid(x_valid), .x_load(x_load), .x_store(x_store), .x_size(x_size),
        .x_signed(x_signed), .x_addr(x_addr), .x_wdata(x_wdata), .x_wen(x_wen),
        .x_rd(x_rd), .x_result(x_result), .x2_wen(x2_wen), .x2_sel(x2_sel), .x2_data(x2_data),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data),
        .redirect(ex_redirect), .redirect_pc(ex_redirect_pc),
        .redirect_exc(ex_redirect_exc), .redirect_exc_n(ex_redirect_exc_n),
        .flags_out(flags_out), .psp(psp), .rsp(rsp), .fp(fp), .tmpl(tmpl), .tmph(tmph), .hlim(hlim),
        .vec(), .ie(), .ie_off()
    );

    // ---- stage 4, with the data memory (1 KB)
    wire        m_valid, m_wen, m2_wen;
    wire [5:0]  m_rd;
    wire [1:0]  m2_sel;
    wire [31:0] m_data, m2_data;
    wire        b_sel, b_we;
    wire [3:0]  b_be;
    wire [31:0] b_addr, b_wdata;
    reg  [31:0] b_rdata = 0;
    reg         b_ready = 0;

    memaccess ma (
        .clk(clk), .reset(reset),
        .x_valid(x_valid), .x_load(x_load), .x_store(x_store), .x_size(x_size),
        .x_signed(x_signed), .x_addr(x_addr), .x_wdata(x_wdata), .x_wen(x_wen),
        .x_rd(x_rd), .x_result(x_result),
        .x2_wen(x2_wen), .x2_sel(x2_sel), .x2_data(x2_data), .stall(mem_stall),
        .d_sel(b_sel), .d_we(b_we), .d_be(b_be), .d_addr(b_addr),
        .d_wdata(b_wdata), .d_rdata(b_rdata), .d_ready(b_ready),
        .m_valid(m_valid), .m_wen(m_wen), .m_rd(m_rd), .m_data(m_data),
        .m2_wen(m2_wen), .m2_sel(m2_sel), .m2_data(m2_data)
    );

    reg [31:0] dmem [0:255];
    integer    dwait = -1;
    always @(posedge clk) begin
        b_ready <= 0;
        if (b_sel && !b_ready) begin
            if (dwait < 0) dwait = $random(seed) & 3;
            if (dwait == 0) begin
                b_ready <= 1;
                if (b_we) begin
                    if (b_be[0]) dmem[b_addr[9:2]][7:0]   <= b_wdata[7:0];
                    if (b_be[1]) dmem[b_addr[9:2]][15:8]  <= b_wdata[15:8];
                    if (b_be[2]) dmem[b_addr[9:2]][23:16] <= b_wdata[23:16];
                    if (b_be[3]) dmem[b_addr[9:2]][31:24] <= b_wdata[31:24];
                end else
                    b_rdata <= dmem[b_addr[9:2]];
                dwait = -1;
            end else dwait = dwait - 1;
        end
    end

    // ---- stage 5
    writeback wb (
        .m_valid(m_valid), .m_wen(m_wen), .m_rd(m_rd), .m_data(m_data),
        .m2_wen(m2_wen), .m2_sel(m2_sel), .m2_data(m2_data),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data)
    );

    // ================================================================ checks
    integer errors = 0;

    task expect(input [8*24-1:0] what, input [31:0] got, input [31:0] want);
        if (got !== want) begin
            errors = errors + 1;
            $display("%0s: got %h, expected %h", what, got, want);
        end
    endtask

    initial begin
        for (i = 0; i < 1024; i = i + 1) cmem[i] = 8'h00;
        for (i = 0; i < 256; i = i + 1)  dmem[i] = 32'h0;
        $readmemh("../minmax.hex", cmem);
        repeat (2) @(posedge clk);
        #1 reset = 0;
        repeat (3000) @(posedge clk);
        #1;
        expect("r7: MIN3 5, -3",             dec.regs.regs_a[7], 32'hFFFFFFFD);
        expect("r8: MAX3 5, -3",             dec.regs.regs_a[8], 32'h00000005);
        expect("r9: MINU3 5, -3",            dec.regs.regs_a[9], 32'h00000005);
        expect("r10: MAXU3 5, -3",            dec.regs.regs_a[10], 32'hFFFFFFFD);
        expect("r11: MIN3 -128, 127",         dec.regs.regs_a[11], 32'hFFFFFF80);
        expect("r12: MAX3 -128, 127",         dec.regs.regs_a[12], 32'h0000007F);
        expect("r13: MINU3 -128, 127",        dec.regs.regs_a[13], 32'h0000007F);
        expect("r14: MAXU3 -128, 127",        dec.regs.regs_a[14], 32'hFFFFFF80);
        expect("r15: MIN3 0, -1",             dec.regs.regs_a[15], 32'hFFFFFFFF);
        expect("r16: MAX3 0, -1",             dec.regs.regs_a[16], 32'h00000000);
        expect("r17: MINU3 0, -1",            dec.regs.regs_a[17], 32'h00000000);
        expect("r18: MAXU3 0, -1",            dec.regs.regs_a[18], 32'hFFFFFFFF);
        expect("r19: MIN3 5, 5",              dec.regs.regs_a[19], 32'h00000005);
        expect("r20: MAXU3 -3, -1",           dec.regs.regs_a[20], 32'hFFFFFFFF);
        expect("r21: MINU3 -3, -1",           dec.regs.regs_a[21], 32'hFFFFFFFD);
        expect("r22: MIN2 -3, 5",             dec.regs.regs_a[22], 32'hFFFFFFFD);
        expect("r23: MAX2 5, -3",             dec.regs.regs_a[23], 32'h00000005);
        expect("r24: MINU2 -1, 0",            dec.regs.regs_a[24], 32'h00000000);
        expect("r25: MAXU2 0, -1",            dec.regs.regs_a[25], 32'hFFFFFFFF);
        expect("r26: ABS -3",                 dec.regs.regs_a[26], 32'h00000003);
        expect("r27: ABS -128",               dec.regs.regs_a[27], 32'h00000080);
        expect("r28: ABS 127",                dec.regs.regs_a[28], 32'h0000007F);
        expect("r29: ABS 0",                  dec.regs.regs_a[29], 32'h00000000);
        expect("r30: chain MIN MAX MIN",      dec.regs.regs_a[30], 32'hFFFFFFFF);
        expect("r31: chain: ABS of it",       dec.regs.regs_a[31], 32'h00000001);
        expect("r0: ABS r0, r0 (-7)",        dec.regs.regs_a[0], 32'h00000007);
        expect("r1: r1 kept",                dec.regs.regs_a[1], 32'h00000005);
        expect("r2: r2 kept",                dec.regs.regs_a[2], 32'hFFFFFFFD);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
