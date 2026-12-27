// cpu.v: the flo32 processor: the five stages of its pipeline, wired together.
//
//   stage1/fetch.v      fetch          (with pc.v and irq_sequence.v: INTR / EXC)
//   stage2/decode.v     decode         (with decoder.v, regfile.v, sequencer.v)
//   stage3/execute.v    execute        (with forward.v, alu.v, mul.v, flags.v, cond.v,
//                                       stackregs.v, scratch.v, tmplh.v, stackcache.v)
//   stage4/memaccess.v  memory access
//   stage5/writeback.v  writeback
//
// It has two ports to the memory system (stage4/memsys.v), both with the cache's
// handshake (sel and the rest held until ready):
//
//   line_*   fetch reads 16-byte lines of code (line_next: the one it will most likely
//            read next, a guess for the cache's early tag; fetch prefetches the line
//            after the one it runs in, and keeps 4 lines, stage1/fetch.v);
//            a store the data port ends drops that line in fetch (the store snoop)
//   data_*   memory access reads and writes bytes, halfwords and words (memsys's d_*)
//
// and the interrupt request: irq = 1 while a device wants an interrupt, irq_num its
// number (the interrupt controller, irqc.v, which gets irq_ack / irq_ack_num back when
// the processor takes it, to mark it in service). While irq is 1 and the I flag
// is 1, fetch injects INTR irq_num (stage1/fetch.v); execute checks again that it is
// still wanted when the INTR gets there (stage3/execute.v). The registers T, S, R, L,
// PSP, RSP, FP and the flags come out to be looked at (by a test bench, or LEDs).
//
// The parameters: RESET_PC, where it starts (the block RAM, with the boot loader),
// and VEC_RESET, VEC after reset: the vector table (INTR 0, the reset, is its first
// entry, so the two are the same). CONS traps to VEC + 16 (exception 4).

module cpu #(
    parameter [31:0] RESET_PC  = 32'hF000_0000,
    parameter [31:0] VEC_RESET = RESET_PC,
    parameter        PREFETCH  = 1,         // fetch's prefetch of the next line: 0 = left out
    parameter        PREDRET   = 1,         // fetch takes a RET itself when it can: 0 = left out
    parameter        STACKC    = 1          // the stack cache (stage3/stackcache.v): 0 = left out
) (
    input  wire         clk,
    input  wire         reset,          // synchronous, active high
    input  wire         irq,            // a device wants an interrupt
    input  wire [7:0]   irq_num,        // its number (the vector)
    input  wire [15:0]  irq_live,       // the controller's lines now (execute's last check)
    output wire         irq_ack,        // that INTR is taken (for one tick) ...
    output wire [7:0]   irq_ack_num,    // ... with this number: the controller marks it in service

    // ---- fetch: lines of code
    output wire         line_sel,
    output wire [31:4]  line_addr,
    input  wire [127:0] line_data,
    input  wire         line_ready,
    output wire [31:4]  line_next,      // the line fetch will most likely read next (a guess)

    // ---- memory access: data
    output wire         data_sel,
    output wire         data_we,
    output wire [3:0]   data_be,
    output wire [31:0]  data_addr,
    output reg  [8:0]   perf,           // events for the performance counters (perf.v), a tick late
    output wire         data_next,      // a load or store comes next (a guess, for the cache) ...
    output wire [31:0]  data_next_addr, // ... at this address
    output wire [31:0]  data_wdata,
    input  wire [31:0]  data_rdata,
    input  wire         data_ready,

    // ---- to look at
    output wire [31:0]  pc,
    output wire [31:0]  t,
    output wire [31:0]  s,
    output wire [31:0]  r,
    output wire [31:0]  l,
    output wire [31:0]  psp,
    output wire [31:0]  rsp,
    output wire [31:0]  fp,
    output wire [3:0]   flags,          // {V, N, Z, C}
    output wire         ie,             // the E flag: interrupts enabled
    output wire         ii              // the I flag: in an interrupt (the interrupt stacks)
);
    // ---------------------------------------------------------------- the request
    // to fetch through a register: irq and I (not while an instruction that may clear
    // I is in execute: ie_off), and the number
    wire         ie_off;
    reg          irq_pending;
    reg  [7:0]   irq_pnum;
    always @(posedge clk) begin
        irq_pending <= !reset & irq & ie & !ie_off;
        irq_pnum    <= irq_num;
    end

    // ---------------------------------------------------------------- stage 1
    wire         f_valid, f_inject, f_pred;
    wire [31:0]  f_pc, f_instr, f_next_instr;
    wire         f_load;
    wire [2:0]   f_len;
    wire         stall, redirect, redirect_exc;
    wire [31:0]  redirect_pc;
    wire [7:0]   redirect_exc_n;

    // the store snoop: a store in stage 4 (x_*: registers), so fetch drops a line of code it
    // holds that the store changes, as soon as the store is there (2026-12-20; before, when
    // the memory had taken it: up to some 20 ticks later, in which the old code could still
    // run). The line comes back as written: the store asks for the bus from this tick on,
    // from x_* or from the store buffer, with no tick between, and goes before fetch. So
    // code just stored may be run when one instruction lies between the store and the jump
    // to it.
    wire        snoop_we;
    wire [31:4] snoop_line;

    wire        r_free;                 // nobody in decode .. memory access writes R (below)
    fetch #(.RESET_PC(RESET_PC), .PREFETCH(PREFETCH), .PREDRET(PREDRET)) fe (
        .r_free(r_free), .r(r),
        .clk(clk), .reset(reset),
        .redirect(redirect), .redirect_pc(redirect_pc),
        .redirect_exc(redirect_exc), .redirect_exc_n(redirect_exc_n),
        .snoop_we(snoop_we), .snoop_line(snoop_line),
        .irq_pending(irq_pending), .irq_num(irq_pnum),
        .stall(stall), .f_valid(f_valid), .f_pc(f_pc), .f_instr(f_instr), .f_len(f_len),
        .f_inject(f_inject), .f_pred(f_pred), .f_next_instr(f_next_instr), .f_load(f_load),
        .line_sel(line_sel), .line_addr(line_addr), .line_data(line_data),
        .line_ready(line_ready), .next_line(line_next), .pc(pc)
    );


    // ---------------------------------------------------------------- stage 2
    wire        advance, ex_redirect;
    wire        p_load, p_store, p_fwd, p_sbwait, p_go, p_lu, p_empty;   // the counters' events
    // the next data access, a guess for the cache's early tag: the one in stage 4 that
    // waits behind the store buffer, else the load or store in execute
    wire        q_wait, n_mem;
    wire [31:0] q_addr, n_addr;
    assign data_next      = q_wait | n_mem;
    assign data_next_addr = q_wait ? q_addr : n_addr;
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
    wire [2:0]  d_sp_sel;  wire [2:0] d_sp_op;
    wire        d_tmp_we, d_tmp_src, d_tl_we, d_th_we, d_th_y2, d_tl_shl, d_tl_shr, d_st_we;
    wire        d_jump, d_tgt;  wire [3:0] d_cond;
    wire        d_trap, d_hl_we, d_loop, d_pred;
    wire        d_vec, d_hw, d_vec_we;  wire [1:0] d_ie;  wire d_rti, d_ralt, d_walt;
    wire [5:0]  d_lim_we;  wire [2:0] d_chk;  wire d_wait;  wire [31:0] d_pc;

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

    // ---------------------------------------------------------------- stage 3
    wire        mem_stall;
    wire        x_valid, x_load, x_store, x_signed, x_wen, x2_wen;
    wire [1:0]  x_size, x2_sel;
    wire [31:0] x_addr, x_wdata, x_result, x2_data;
    wire [5:0]  x_rd;
    wire        e_wr_r;
    assign snoop_we   = x_valid & x_store;
    assign snoop_line = x_addr[31:4];

    // for a RET in fetch: an older instruction that writes R is on its way (the one in
    // writeback passes through the register file to r)
    localparam [5:0] R_ = 6'b100010;
    assign r_free = !(f_valid & ((d_wen & (d_rd == R_)) | (d_x2_wen & (d_x2_sel == 2'd2)))) &
                    !e_wr_r &
                    !(x_valid & ((x_wen & (x_rd == R_)) | (x2_wen & (x2_sel == 2'd2))));

    wire        x_sc;                   // a load the stack cache answered
    execute #(.VEC_RESET(VEC_RESET), .STACKC(STACKC)) ex (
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
        .irq(irq), .irq_num(irq_num), .irq_live(irq_live),
        .advance(advance), .p_go(p_go), .p_lu(p_lu), .p_empty(p_empty), .mem_stall(mem_stall),
        .x_valid(x_valid), .x_load(x_load), .x_store(x_store), .x_size(x_size),
        .x_signed(x_signed), .x_addr(x_addr), .n_mem(n_mem), .n_addr(n_addr),
        .x_wdata(x_wdata), .x_wen(x_wen),
        .x_rd(x_rd), .x_result(x_result), .x_sc(x_sc), .x2_wen(x2_wen), .x2_sel(x2_sel), .x2_data(x2_data),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data),
        .redirect(ex_redirect), .redirect_pc(ex_redirect_pc),
        .redirect_exc(ex_redirect_exc), .redirect_exc_n(ex_redirect_exc_n),
        .flags_out(flags), .psp(psp), .rsp(rsp), .fp(fp), .tmpl(), .tmph(), .hlim(),
        .vec(), .ie(ie), .ii(ii), .e_wr_r(e_wr_r), .ie_off(ie_off), .irq_ack(irq_ack), .irq_ack_num(irq_ack_num)
    );

    // ---------------------------------------------------------------- stage 4
    wire        m_valid, m_wen, m2_wen;
    wire [5:0]  m_rd;
    wire [1:0]  m2_sel;
    wire [31:0] m_data, m2_data;

    memaccess ma (
        .clk(clk), .reset(reset),
        .x_valid(x_valid), .x_load(x_load), .x_store(x_store), .x_size(x_size),
        .x_signed(x_signed), .x_addr(x_addr), .x_wdata(x_wdata), .x_wen(x_wen),
        .x_rd(x_rd), .x_result(x_result),
        .x2_wen(x2_wen), .x2_sel(x2_sel), .x2_data(x2_data), .stall(mem_stall),
        .d_sel(data_sel), .d_we(data_we), .d_be(data_be), .d_addr(data_addr),
        .d_wdata(data_wdata), .d_rdata(data_rdata), .d_ready(data_ready),
        .m_valid(m_valid), .m_wen(m_wen), .m_rd(m_rd), .m_data(m_data),
        .m2_wen(m2_wen), .m2_sel(m2_sel), .m2_data(m2_data),
        .p_load(p_load), .p_store(p_store), .p_fwd(p_fwd), .p_sbwait(p_sbwait),
        .q_wait(q_wait), .q_addr(q_addr)
    );

    // ---------------------------------------------------------------- the counters' events
    // each tick is one of: an instruction step goes on (0), stage 4 holds (1), a
    // load-use or WAIT hold (2), execute empty (3); and events: a redirect from execute
    // (4: a jump taken, CALL, RET, INTR, EXC, ...), a load (5), a store (6), a load
    // answered by the store buffer or the stack cache (7), a tick waiting for the store
    // buffer (8). A load the stack cache answered is no load for stage 4 (x_sc instead).
    // Through a register, so the counters add nothing to the pipeline's paths.
    wire p_sc = x_valid & x_sc & !mem_stall;
    always @(posedge clk)
        perf <= reset ? 9'h0 :
                {p_sbwait, p_fwd | p_sc, p_store, p_load | p_sc, ex_redirect,
                 !mem_stall & p_empty, !mem_stall & p_lu, mem_stall, p_go};

    // ---------------------------------------------------------------- stage 5
    writeback wb (
        .m_valid(m_valid), .m_wen(m_wen), .m_rd(m_rd), .m_data(m_data),
        .m2_wen(m2_wen), .m2_sel(m2_sel), .m2_data(m2_data),
        .w_en(w_en), .w_sel(w_sel), .w_data(w_data),
        .w2_en(w2_en), .w2_sel(w2_sel), .w2_data(w2_data)
    );
endmodule
