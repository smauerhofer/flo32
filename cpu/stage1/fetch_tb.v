// fetch_tb.v: tests fetch.v.
//
//   make test-fetch
// or by hand:
//   iverilog -g2005 -o fetch_tb.vvp fetch_tb.v fetch.v pc.v irq_sequence.v
//   vvp fetch_tb.vvp
//
// It makes a program of random instructions, 1 to 4 bytes, in 64 KB of memory. An
// instruction that runs over the end of its line is cut off there: the next one is at the
// start of the next line, and fetch must deliver the missing bytes as 0. A simple line memory answers the line port
// after a random 1 to 8 ticks and checks that line_sel and line_addr are held.
//
// Phase 1 runs straight through, never stalled, to measure the speed.
// Phase 2 stalls the fetch at random, redirects it at random to the start of some
// instruction (a taken branch; now and then with an exception, as decode does for an
// undefined opcode), and makes interrupts pending at random, with a random number.
// For an interrupt or an exception it plays the later stages: when the injected INTR
// or EXC reaches decode it clears irq_pending (the I flag goes to 0), and a few ticks
// later it redirects to a random instruction (the jump to the handler). A random branch
// can come before that; then an interrupt still pending must be injected again.
//
// Every instruction that comes out is checked: PC, the 4 bytes, the length, and
// f_inject. An injected instruction must be EXC n right after a redirect with an
// exception (even with an interrupt pending), else INTR irq_num, with f_pc = the
// address of the next instruction of the program (the PC did not move). Between it and
// the jump nothing may come out.
//
// (2026-12-17) Phase 2 also jumps back a little now and then (a loop, a return: lines the
// line store still holds), and drops lines at random with the store snoop (snoop_we, a
// line near the PC; the memory stays as it is, so nothing may change but the fills).
//
// (2026-12-27) Phase 2 plays R too (PREDRET = 1, as in cpu.v): r_free and r change at
// random, r is the address of some instruction, now and then with bit 31 set. A RET (0x01)
// that goes into f_* while r_free is 1 and r's bit 31 is 0 must come out with f_pred = 1,
// and the next instruction is the one at r; any other instruction has f_pred = 0 and is
// followed by the next one in the program.
//
// Phase 3 runs a loop over 2 lines, then one over 15 (with the line prefetched behind it
// 16: all the line store holds), and counts their line reads: after the first rounds there
// must be none. A snoop of the loop's line must then cost a read again.

`timescale 1ns/1ps

module fetch_tb;
    parameter PROG_END = 32'h0000_F000;   // the program fills 0 .. PROG_END-1
    parameter MAX_INS  = 40000;
    parameter PHASE2   = 50000;           // instructions checked in phase 2

    reg clk = 0;
    always #18.5 clk = ~clk;              // 27 MHz

    reg          reset = 1;
    reg          redirect = 0;
    reg  [31:0]  redirect_pc = 0;
    reg          redirect_exc = 0;
    reg  [7:0]   redirect_exc_n = 0;
    reg          irq_pending = 0;
    reg  [7:0]   irq_num = 0;
    reg          stall = 0;
    wire         f_valid;
    wire [31:0]  f_pc, f_instr;
    wire [2:0]   f_len;
    wire         f_inject, f_pred;
    wire [31:0]  pc;
    wire         line_sel;
    wire [31:4]  line_addr;
    reg  [127:0] line_data = 0;
    reg          line_ready = 0;
    reg          snoop_we = 0;
    reg  [31:4]  snoop_line = 0;

    reg          r_free = 0;              // for a RET: R is settled ...
    reg  [31:0]  r = 0;                   // ... and its value
    integer      r_idx = 0;               // the instruction at r

    // The program here starts at 0, so the PC must too (the default is 0xF000_0000).
    fetch #(.RESET_PC(32'h0000_0000), .PREDRET(1)) dut (
        .r_free(r_free), .r(r),
        .clk(clk), .reset(reset),
        .redirect(redirect), .redirect_pc(redirect_pc),
        .redirect_exc(redirect_exc), .redirect_exc_n(redirect_exc_n),
        .snoop_we(snoop_we), .snoop_line(snoop_line),
        .irq_pending(irq_pending), .irq_num(irq_num),
        .stall(stall), .f_valid(f_valid), .f_pc(f_pc), .f_instr(f_instr), .f_len(f_len),
        .f_inject(f_inject), .f_pred(f_pred), .f_next_instr(), .f_load(),
        .line_sel(line_sel), .line_addr(line_addr), .line_data(line_data),
        .line_ready(line_ready), .next_line(), .pc(pc)
    );

    // ================================================================ the program
    reg [7:0]  mem     [0:65535];
    reg [31:0] exp_pc  [0:MAX_INS-1];
    reg [31:0] exp_ins [0:MAX_INS-1];
    reg [2:0]  exp_len [0:MAX_INS-1];
    integer    n_ins = 0;
    integer    seed  = 7;

    integer a, i, l, crossings = 0, skips = 0;
    initial begin
        for (a = 0; a < 65536; a = a + 1) mem[a] = $random(seed);
        a = 0;
        while (a + 4 <= PROG_END && n_ins < MAX_INS) begin
            l = 1 + ($random(seed) & 3);
            mem[a] = {l[1:0] - 2'd1, 6'h00} | ($random(seed) & 8'h3F);
            if (l == 1 && ($random(seed) & 15) == 0) mem[a] = 8'h01;       // RET, more often
            for (i = 1; i < l; i = i + 1) mem[a + i] = $random(seed);
            // no UNEXT (0x48, byte 1 bits 7..4 = 0): fetch takes its jump (2026-12-16),
            // and this program runs straight through (loop_tb tests UNEXT's jump)
            // (nor one at offset 15, whose byte 1 is read as 0: the assembler never puts
            // one there)
            if (mem[a] == 8'h48) begin
                mem[a + 1] = mem[a + 1] | 8'h80;
                if ((a & 15) == 15) mem[a] = 8'h49;
            end
            if ((a % 16) + l > 16) crossings = crossings + 1;
            exp_pc[n_ins]  = a;
            exp_len[n_ins] = l;
            // a SKIP (0x3C, 2026-12-16): the next instruction is at the next line's start;
            // the rest of this line (random bytes) is never fetched
            if (mem[a] == 8'h3C) begin
                a = (a | 15) + 1;
                skips = skips + 1;
            end else if ((a % 16) + l > 16)
                a = (a | 15) + 1;               // cut off: on at the next line's start
            else
                a = a + l;
            n_ins = n_ins + 1;
        end
        // the 4 bytes fetch must deliver: 0 past the end of the line
        for (i = 0; i < n_ins; i = i + 1)
            for (l = 0; l < 4; l = l + 1)
                exp_ins[i][8*l +: 8] = ((exp_pc[i] % 16) + l < 16) ? mem[exp_pc[i] + l] : 8'h00;
    end

    // ================================================================ the line memory
    integer      wait_n = 0, fills = 0, port_errors = 0;
    reg  [31:4]  held_addr;
    reg          busy = 0;
    integer      k;

    always @(posedge clk) begin
        line_ready <= 0;
        if (line_sel && !line_ready) begin
            if (!busy) begin
                busy      <= 1;
                held_addr <= line_addr;
                wait_n    <= $random(seed) & 7;
            end else begin
                if (line_addr !== held_addr) begin
                    port_errors = port_errors + 1;
                    $display("%t line_addr changed during a fill", $realtime);
                end
                if (wait_n == 0) begin
                    for (k = 0; k < 16; k = k + 1)
                        line_data[8*k +: 8] <= mem[{line_addr[15:4], 4'b0000} + k];
                    line_ready <= 1;
                    busy       <= 0;
                    fills      =  fills + 1;
                end else
                    wait_n <= wait_n - 1;
            end
        end else if (!line_sel && busy) begin
            port_errors = port_errors + 1;
            $display("%t line_sel dropped during a fill", $realtime);
            busy <= 0;
        end
    end

    // ================================================================ checking
    integer idx = 0, checked = 0, errors = 0, ticks = 0, phase = 1;
    integer redirects = 0, target, irq_ticks = 0;
    integer interrupts = 0, exceptions = 0, injected = 0, exc_redirects = 0;
    integer jump_in   = -1;      // ticks to the jump to the handler; -1: none coming
    reg     seq_done  = 0;       // INTR / EXC is out; nothing more until the jump
    reg     exc_exp   = 0;       // an exception was asked for: EXC exc_n_exp comes next
    reg [7:0] exc_n_exp = 0;
    reg [31:0] ref_instr;
    reg     irq_prev  = 0;       // at the edge before: an interrupt pending, f_* loaded,
    reg     took_prev = 0;       // no redirect
    reg     redir_prev = 0;
    reg     ld_free = 0;         // r_free, r and r_idx at the edge that loaded f_*
    reg [31:0] ld_r = 0;
    integer ld_idx = 0;
    integer rets = 0, rets_pred = 0;
    // phase 3, the loop
    integer rounds = 0, loop_start = 0, loop_end = 0;

    task fail(input [8*40-1:0] what);
        begin
            errors = errors + 1;
            if (errors <= 20)
                $display("%t #%0d: %0s: got pc %h ins %h len %0d inject %b", $realtime,
                         idx, what, f_pc, f_instr, f_len, f_inject);
        end
    endtask

    task check;
        begin
            if (seq_done)
                fail("an instruction before the jump");
            else if (idx >= n_ins)
                fail("ran past the end of the program");
            else if (f_inject) begin
                ref_instr = exc_exp ? {16'h0, exc_n_exp, 8'h4A} : {16'h0, irq_num, 8'h49};
                if (!exc_exp && !irq_prev)
                    fail("injected with nothing pending");
                if (f_pc !== exp_pc[idx] || f_instr !== ref_instr || f_len !== 3'd2)
                    fail("wrong injected instruction");
                if (f_pred !== 1'b0) fail("f_pred with an injected instruction");
                if (exc_exp) exceptions = exceptions + 1;
                else         interrupts = interrupts + 1;
                injected = injected + 1;
                // the later stages: I = 0 (an interrupt), then the jump to the handler
                seq_done    = 1;
                if (!exc_exp) irq_pending <= 0;
                exc_exp     = 0;
                jump_in     = $random(seed) & 3;
            end else begin
                if (exc_exp)
                    fail("the exception was not injected first");
                if (irq_prev && took_prev && !redir_prev)
                    fail("not injected while an interrupt was pending");
                if (f_pc !== exp_pc[idx] || f_instr !== exp_ins[idx] ||
                    f_len !== exp_len[idx])
                    fail("wrong instruction");
                if (exp_ins[idx][7:0] == 8'h01) begin              // a RET
                    rets = rets + 1;
                    if (f_pred !== (ld_free & !ld_r[31])) fail("RET: wrong f_pred");
                    if (ld_free & !ld_r[31]) begin                 // fetch goes on at r
                        rets_pred = rets_pred + 1;
                        idx = ld_idx - 1;
                    end
                end else if (f_pred !== 1'b0)
                    fail("f_pred without a RET");
                idx     = idx + 1;
                checked = checked + 1;
            end
        end
    endtask

    always @(posedge clk) if (!reset) begin
        ticks = ticks + 1;
        if (irq_pending) irq_ticks = irq_ticks + 1;

        // what decode does at this edge, with the values from before it
        if (f_valid && !stall && !redirect)
            check;
        irq_prev   = irq_pending;
        took_prev  = !stall || !f_valid;
        redir_prev = redirect;
        if (took_prev) begin ld_free = r_free; ld_r = r; ld_idx = r_idx; end
        if (redirect) begin
            idx       = target;
            seq_done  = 0;
            jump_in   = -1;
            exc_exp   = redirect_exc;
            exc_n_exp = redirect_exc_n;
        end

        // what decode and the later stages do in the next tick
        if (phase == 3) begin
            stall    <= 0;
            redirect <= 0;
            if (idx == loop_end - 1 && f_valid && !redirect) begin
                target      = loop_start;
                redirect    <= 1;
                redirect_pc <= exp_pc[loop_start];
                rounds      = rounds + 1;
            end
        end
        if (phase == 2) begin
            stall    <= ($random(seed) & 3) == 0;
            redirect <= 0;
            redirect_exc <= 0;
            snoop_we   <= ($random(seed) & 15) == 0;            // a store near the PC
            snoop_line <= pc[31:4] + (($random(seed) & 3) - 1);
            r_free <= $random(seed);
            if (($random(seed) & 3) == 0) begin
                i      = ($random(seed) & 32'h7FFF_FFFF) % (n_ins - 64);
                r_idx <= i;
                r     <= exp_pc[i] | ((($random(seed) & 7) == 0) ? 32'h8000_0000 : 32'h0);
            end
            if (!irq_pending && !seq_done && ($random(seed) & 63) == 0) begin
                irq_pending <= 1;
                irq_num     <= $random(seed);
            end
            if (jump_in == 0 || ($random(seed) & 31) == 0) begin
                // the jump to the handler, or a branch (now and then with an exception);
                // every other branch goes back a little (a loop, a return)
                if (($random(seed) & 1) && idx > 20)
                    target  = idx - 1 - (($random(seed) & 32'h7FFF_FFFF) % 16);
                else
                    target  = ($random(seed) & 32'h7FFF_FFFF) % (n_ins - 64);
                redirect    <= 1;
                redirect_pc <= exp_pc[target];
                if (($random(seed) & 7) == 0) begin
                    redirect_exc   <= 1;
                    redirect_exc_n <= $random(seed);
                    exc_redirects  = exc_redirects + 1;
                end
                redirects   = redirects + 1;
                jump_in     = -1;
            end else if (jump_in > 0)
                jump_in = jump_in - 1;
        end
    end

    // ================================================================ the run
    integer t0, f0, f1, r0;

    // a loop over n lines, from an instruction in the middle of a line to one in the last
    task run_loop(input integer n);
        begin
            phase = 0;
            loop_start = 1000;
            while (exp_pc[loop_start] % 16 < 6 || exp_pc[loop_start] % 16 > 10)
                loop_start = loop_start + 1;
            loop_end = loop_start + 1;
            while (exp_pc[loop_end] < (exp_pc[loop_start] & ~15) + 16 * (n - 1) + 6)
                loop_end = loop_end + 1;
            rounds = 0;
            @(posedge clk);
            target      = loop_start;
            redirect    <= 1;
            redirect_pc <= exp_pc[loop_start];
            @(posedge clk);
            redirect    <= 0;
            phase       = 3;
            wait (rounds >= 8);  f0 = fills;  t0 = ticks;
            wait (rounds >= 108); f1 = fills;
            $display("phase 3: a loop of %0d instructions over %0d lines: %0d line reads in 100 rounds, %0.1f ticks a round",
                     loop_end - loop_start, n, f1 - f0, (ticks - t0) / 100.0);
            if (f1 - f0 > 0) begin
                errors = errors + 1;
                $display("the loop reads its lines again");
            end
            @(posedge clk);
            snoop_line <= exp_pc[loop_start] >> 4;           // a store into the loop's line
            snoop_we   <= 1;
            @(posedge clk);
            snoop_we   <= 0;
            f0 = fills;
            r0 = rounds;
            wait (rounds >= r0 + 10);
            $display("         after a store into its line: %0d line reads in 10 rounds", fills - f0);
            if (fills - f0 < 1) begin
                errors = errors + 1;
                $display("the store into the loop's line was not seen");
            end
        end
    endtask

    initial begin
        #1;
        $display("program: %0d instructions, %0d bytes, %0d cross the end of a line, %0d SKIPs",
                 n_ins, exp_pc[n_ins-1] + exp_len[n_ins-1], crossings, skips);
        repeat (4) @(posedge clk);
        reset <= 0;

        // ---- phase 1: straight through
        t0 = ticks;
        wait (idx >= n_ins - 8);
        @(posedge clk);
        $display("phase 1: %0d instructions in %0d ticks, %0.3f per tick, %0d line fills",
                 idx, ticks - t0, idx * 1.0 / (ticks - t0), fills);

        // ---- phase 2: random stalls and redirects
        @(posedge clk);
        target      = 0;
        redirect    <= 1;
        redirect_pc <= exp_pc[0];
        @(posedge clk);             // phase 2 a tick later: at the same edge its branch below
        phase       = 2;            // could clear redirect before it is seen (a race)
        checked     = 0;
        wait (idx < n_ins - 8);
        wait (checked >= PHASE2 || idx >= n_ins - 8);
        @(posedge clk);
        $display("phase 2: %0d instructions checked, %0d redirects, %0d ticks with an interrupt pending",
                 checked, redirects, irq_ticks);
        $display("         %0d INTR, %0d EXC injected (%0d redirects asked for an exception)",
                 interrupts, exceptions, exc_redirects);
        $display("         %0d RET, %0d of them taken in fetch", rets, rets_pred);
        if (interrupts < 100 || exceptions < 100) begin
            errors = errors + 1;
            $display("too few interrupts or exceptions");
        end
        if (rets_pred < 200 || rets - rets_pred < 200) begin
            errors = errors + 1;
            $display("too few RETs of one kind");
        end

        // ---- phase 3: loops that fit the line store; their line reads
        phase = 0;
        snoop_we <= 0;
        stall    <= 0;
        r_free   <= 0;
        wait (!seq_done);
        irq_pending <= 0;
        repeat (20) @(posedge clk);
        run_loop(2);
        run_loop(15);
        phase = 0;

        if (errors == 0 && port_errors == 0)
            $display("PASS");
        else
            $display("FAIL: %0d instruction errors, %0d line port errors", errors, port_errors);
        $finish;
    end

    initial begin
        #100_000_000;
        $display("FAIL: timeout");
        $finish;
    end
endmodule
