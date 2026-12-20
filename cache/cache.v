// cache.v: a cache in front of the 8 MB of SDRAM of the Tang Nano 20K.
//
//   2-way set-associative, write-back, write-allocate, LRU (2026-12-15; until then
//   direct-mapped, 512 lines).
//   Lines of 16 bytes, aligned to 16 bytes, read and written as one SDRAM burst of 4.
//   2^INDEX_BITS sets of 2 lines: 256 sets by default, so 8 KB.
//   The SDRAM controller under it (sdram.v) also keeps the SDRAM refreshed; that
//   needs nothing from the processor.
//
// Block memory: the data of both ways is one RAM of 512 x 128 bits (4 blocks), the
// line of way w of set s at {w, s}; the tags of a set are one word of 27 bits,
// {lru, way 1: valid, dirty, tag, way 0: valid, dirty, tag}, 256 x 27 bits (1 block).
// So the 2 ways cost no more block RAM than the 512 direct-mapped lines did. Only one
// way's data is read in a tick: the way that hits is known a tick early, from the tag
// read early (see timing), and picks the data RAM's read address.
//
// Replacement: lru is the way to replace next. Every hit, and every fill, makes the
// way used the most recent (lru = the other way); a read hit writes the tag word only
// when that changes lru. A miss fills an empty way first, else the lru way. A line of
// the write-through region that is in the cache but not to be used (see below) is
// read again into its own way, so a tag is never in both ways of a set.
//
// ---------------------------------------------------------------- addresses
// Byte addresses, 23 bits, 0x000000 - 0x7FFFFF. With INDEX_BITS = 8:
//
//   bits  22..12   11..4   3..2           1..0
//         tag      set     word in line   ignored: cpu_be picks the bytes
//
// Addresses 4 KB apart (and not in the same 16 bytes) go into the same set: two of
// them fit; a third throws out the one used least recently.
//
// ---------------------------------------------------------------- the processor side
// A 32-bit bus on clk, the clock of the cache and of the SDRAM. The same handshake as
// the video unit: the processor sets cpu_sel, cpu_we, cpu_be, cpu_addr and cpu_wdata
// and holds them until cpu_ready is 1. That tick ends the access; for a read,
// cpu_rdata is valid during it.
//   cpu_be:   one bit for each byte of the word, bit 0 for bits 7..0 (the byte at
//             address 4n, little-endian). A read always returns the whole word.
//             A byte bus uses one bit of it, after (cpu_addr[1:0]).
//
//   - a hit, read or write:           cpu_ready 1 tick after cpu_sel (2 ticks in all)
//   - a miss on a clean or empty line: one burst read, then as a hit
//   - a miss on a dirty line:          one burst write of the old line, one burst read of
//                                      the new one, then as a hit
//   A refresh due at the time adds its few ticks. After reset the cache first clears
//   its tags (256 ticks) and the SDRAM goes through its 200 us power-up; accesses wait.
//
// cpu_rline is the whole 16-byte line the word of a read comes from (the byte at
// offset k in bits 8k+7..8k), valid in the same tick as cpu_rdata. The fetch stage
// reads its lines with it: a read of the line's first word, then cpu_rline.
//
// A write to a line that is not in the cache reads the line first (write-allocate),
// then writes the bytes into it. A line goes back to the SDRAM only when another
// line takes its place. Nothing else may write the SDRAM behind the cache's back.
//
// ---------------------------------------------------------------- write-through
// The video unit reads its pictures and text straight from the SDRAM, so what the
// processor writes there must not wait in the cache. Writes to WT_FROM - WT_TO (byte
// addresses, whole lines: the low 4 bits do not count) go into the write-combining
// buffer: one line, "pending", and a bit for each of its 16 bytes, which says whether it
// was written (wc_mask). Only those bytes go to the SDRAM, in one burst of 16 bytes (the
// others are masked by the SDRAM's DQM), so a write needs nothing of the line: it is not
// read first (2026-12-20; until then every new line was read into the cache, then
// written back whole). The pending line goes out
//   - when the processor writes to another line of the region: that line waits for it,
//   - when the processor reads the pending line, unless the cache holds it (below),
//   - at the latest WC_TICKS ticks after it became pending (counted from the first
//     write, not the last: a loop on one byte cannot keep it out of the SDRAM).
// So 16 bytes written one after the other cost one burst, not 16, and the video unit
// sees what was written at the latest about WC_TICKS ticks later (plus a burst of the
// video unit and a refresh that may be in the way): 512 ticks are 12 us at 42 MHz, less
// than one line of the screen. A byte loop may take up to WC_TICKS / 16 ticks a byte
// and still fill each line with one burst.
//   - a write there:       cpu_ready as any hit, 1 tick after cpu_sel; if another
//                          line is pending, it goes out first (about 8 ticks more)
// A miss elsewhere, or a read of another line of the region, leaves the line pending.
// By default the region is the top 512 KB, 0x780000 - 0x7FFFFF, where the video
// unit's screen goes (326,400 bytes). Set WT_FROM > WT_TO for no such region.
//
// Reads of the region: the blitter (../display/blitter.v) writes the SDRAM there behind
// the cache's back, so a line of the region in the cache may be old. Only one can hit:
// the last one read (rg_addr, while rg_valid), and only until the blitter asks for its
// next write (blit_req & blit_we). Every other read is a miss, and the line is read from
// the SDRAM again. A write to that line goes into the cache as well as the buffer, so
// reading and writing one line in turns costs one read and one write of it; a write that
// finds the line there no more (or its tag not read early) clears rg_valid instead.
//   blit_flush: the blitter is about to start; the pending line goes out at once (as
//               when its time is up), and wc_pending says when it is out.
//
// A line of the region in the cache is always clean, so it is never written back.
//
// ---------------------------------------------------------------- the blitter's port
// blit_* go straight through to the SDRAM controller's blitter port (its breq, ...):
// reads of 1 or 2 units and single units written, after the cache's own accesses.
// See sdram.v.
//
// ---------------------------------------------------------------- the video port
// vid_req, vid_addr, vid_count, vid_word, vid_valid and vid_ack go straight through to
// the SDRAM controller (its vreq, vaddr, vcount, vword, vvalid and vack): row bursts
// for the video unit, ahead of the cache's own reads. They do not look into the
// cache, which is why the video region must be write-through.
//
// ---------------------------------------------------------------- timing
// cpu_ready ends the processor's access and so its stall: it is on the processor's
// critical path, and must come from registers as far as it can. The handshake holds
// the address, cpu_we and cpu_sel from cpu_sel until cpu_ready, and S_CHECK always
// follows a tick of S_IDLE with cpu_sel (S_CHECK lasts one tick). So what S_CHECK needs
// to know of the access is worked out in S_IDLE and kept in registers (hit_q, wr_q,
// wtw_q, ok_q, m0_q, m1_q, same_q, rg_q, through_q), and S_CHECK starts at registers,
// not at the bus's multiplexer of the two masters and its address decode. The
// write-combining buffer (wc_valid, wc_addr) only changes in the tick that leaves
// S_CHECK or S_FLUSH, so what S_IDLE found still holds. (rg_valid may be cleared by the
// blitter meanwhile: the access then sees the line as it was a tick before.)
//
// The tag a tick early (2026-12-11): the hit itself is worked out in S_IDLE, a tick
// before S_CHECK, and cpu_ready comes from a register (rdy_q): the tag RAM's
// slow output (2.3 ns) and the compare are off the processor's critical path, and a
// hit still takes 2 ticks. For that the tag RAM must have read the access's line at
// the edge where cpu_sel came: before the access was there. So while no access is
// going on, or the one going on ends in this tick (cpu_ready), the tag RAM reads the
// line of the access that comes next, as the bus guesses it (hint_addr: stage 3's
// load or store, or what fetch will ask for: see membus.v); while an access is still
// going on (S_IDLE, a miss, a flush of the pending line, ...) it reads that one's. In S_IDLE with cpu_sel
// the tag that came out is used only if it is the access's line (rd_q, the index the
// RAM read, is the access's index); if that line's tag was written at that edge
// (rd_wr_q: a write hit just before), the value written (wd_q) is used instead.
// If the guess was wrong, S_CHECK answers nothing and goes back to S_IDLE (the tag
// RAM reads the access's own line meanwhile), and the next S_IDLE gets it right: 2
// ticks more for that access. After a miss the line comes in with S_FILL, which marks
// it (filled_q, the way in victim_q), so the hit after the fill needs no new guess.
//
// The way (2-way, 2026-12-15): in S_IDLE the early tag word also says which way holds
// the access's line (e_m1), and the data RAM reads that way's line at the edge into
// S_CHECK (rd_way, kept in way_q). Its path, from the tag RAM's output through one
// 11-bit compare to the data RAM's address, ends at a block RAM, not at the stall
// network. In S_CHECK, on a miss, the data RAM reads the line of the way to be
// replaced (victim), so S_EVICT has it for the write-back.
//
// ---------------------------------------------------------------- the SDRAM's clock
// EXT_CLK and clk_sdram go to the SDRAM controller: see sdram.v. Above about 60 MHz
// the SDRAM needs a phase-shifted clock from the PLL.

module cache #(
    parameter INDEX_BITS = 8,          // 2^INDEX_BITS sets of 2 lines of 16 bytes
    parameter CLK_MHZ    = 27,         // the frequency of clk, in MHz
    parameter CAS        = 2,          // CAS latency of the SDRAM, 2 or 3
    parameter RD_LAT     = CAS + 1,    // see sdram.v
    parameter REFRESH_NS = 7800,       // see sdram.v
    parameter [22:0] WT_FROM = 23'h780000,   // the write-through region, see above
    parameter [22:0] WT_TO   = 23'h7FFFFF,
    parameter WC_TICKS   = 512,        // a pending line goes out at the latest this late (< 1024)
    parameter EXT_CLK    = 0,          // see sdram.v
    parameter RD_NEG     = 0           // see sdram.v
) (
    input  wire        clk,
    input  wire        clk_sdram,      // see sdram.v: used only with EXT_CLK = 1
    input  wire        reset,          // synchronous, active high

    // The processor
    input  wire        cpu_sel,
    input  wire        cpu_we,
    input  wire [3:0]  cpu_be,
    input  wire [22:0] cpu_addr,
    input  wire [31:0] cpu_wdata,
    output wire [31:0] cpu_rdata,
    output wire [127:0] cpu_rline,     // the whole line of a read
    output wire        cpu_ready,
    input  wire [22:4] hint_addr,      // the line of the access that comes next (a guess)

    // The video unit: row bursts, on clk
    input  wire         vid_req,
    input  wire [22:4]  vid_addr,
    input  wire [6:0]   vid_count,
    output wire [31:0]  vid_word,
    output wire         vid_valid,
    output wire         vid_ack,

    // The blitter: row bursts, read and written, on clk (see sdram.v), and the pending line
    input  wire         blit_req,
    input  wire         blit_we,
    input  wire [22:4]  blit_addr,
    input  wire [1:0]   blit_count,
    output wire         blit_valid,     // its words read come in vid_word
    output wire         blit_ack,
    output wire         blit_take,
    output wire [1:0]   blit_wi,
    input  wire [31:0]  blit_wdata,
    input  wire [3:0]   blit_be,
    input  wire         blit_flush,     // the pending line out now
    output wire         wc_pending,     // a line of the region waits in the buffer

    // The SDRAM
    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_wen_n,
    output wire [3:0]  O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    inout  wire [31:0] IO_sdram_dq
);
    localparam SETS     = 1 << INDEX_BITS;
    localparam TAG_BITS = 19 - INDEX_BITS;
    localparam WW       = TAG_BITS + 2;            // a way's tag field: {valid, dirty, tag}
    localparam TW       = 2 * WW + 1;              // a set's tag word: {lru, way 1, way 0}

    wire [INDEX_BITS-1:0] index = cpu_addr[INDEX_BITS+3:4];
    wire [TAG_BITS-1:0]   tag   = cpu_addr[22:INDEX_BITS+4];

    // ================================================================ the SDRAM
    reg          mem_req;
    reg          mem_we;
    reg  [22:4]  mem_addr;
    wire         flushing;             // the write is the pending line's, else an eviction's
    wire [127:0] out_line;             // the line written (see S_EVICT, S_FLUSH)
    wire [15:0]  out_be;               // its bytes to write: all of a dirty line
    wire         mem_rvalid;           // a line read comes in vid_word, a word a tick
    wire [1:0]   mem_ridx;
    wire         mem_ack;

    sdram #(
        .CLK_MHZ(CLK_MHZ), .CAS(CAS), .RD_LAT(RD_LAT), .REFRESH_NS(REFRESH_NS),
        .EXT_CLK(EXT_CLK), .RD_NEG(RD_NEG)
    ) sdram (
        .clk(clk), .clk_sdram(clk_sdram), .reset(reset),
        .req(mem_req), .we(mem_we), .addr(mem_addr),
        .wline(out_line), .wbe(out_be), .rvalid(mem_rvalid), .ridx(mem_ridx), .ack(mem_ack),
        .vreq(vid_req), .vaddr(vid_addr), .vcount(vid_count),
        .vword(vid_word), .vvalid(vid_valid), .vack(vid_ack),
        .breq(blit_req), .bwe(blit_we), .baddr(blit_addr), .bcount(blit_count),
        .bvalid(blit_valid), .back(blit_ack), .bwtake(blit_take), .bwi(blit_wi),
        .bwdata(blit_wdata), .bwbe(blit_be),
        .O_sdram_clk(O_sdram_clk),     .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n),   .O_sdram_ras_n(O_sdram_ras_n),
        .O_sdram_cas_n(O_sdram_cas_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm),     .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba),       .IO_sdram_dq(IO_sdram_dq)
    );

    // ================================================================ memories
    // Simple dual-port: one port writes, the other reads. The data RAM reads at the
    // processor's set, in way rd_way; the tag RAM at rd_index. Their outputs belong to
    // the address of the tick before.
    // A read and a write of the same address at one edge: what is read then is never
    // used (the data: see the states; the tags: rd_wr_q, wd_q), so no_rw_check, else
    // yosys builds a bypass for it (a register and a mux for every bit).
    (* no_rw_check *) reg [TW-1:0] tag_ram  [0:SETS-1];     // {lru, way 1, way 0}

    wire [127:0] line_q;                                    // the data RAM's output (below)
    reg [TW-1:0] tag_q;
    // the tag RAM's read address: the access's own set while one starts (S_IDLE with
    // cpu_sel: S_CHECK needs its tags for a miss) or is tried again, else the guess
    wire                  own_line;        // (below)
    wire                  rd_way;          // (below)
    wire [INDEX_BITS-1:0] hint_index = hint_addr[INDEX_BITS+3:4];
    wire [INDEX_BITS-1:0] rd_index   = own_line ? index : hint_index;
    always @(posedge clk) begin
        tag_q  <= tag_ram[rd_index];
    end

    // the fields of a tag word
    function          f_valid(input [TW-1:0] w, input way);
        f_valid = way ? w[WW+WW-1] : w[WW-1];
    endfunction
    function          f_dirty(input [TW-1:0] w, input way);
        f_dirty = way ? w[WW+WW-2] : w[WW-2];
    endfunction
    function [TAG_BITS-1:0] f_tag(input [TW-1:0] w, input way);
        f_tag = way ? w[WW+TAG_BITS-1:WW] : w[TAG_BITS-1:0];
    endfunction
    // the word with way's field set to fld, and lru = the other way
    function [TW-1:0] f_use(input [TW-1:0] w, input way, input [WW-1:0] fld);
        f_use = way ? {1'b0, fld, w[WW-1:0]} : {1'b1, w[2*WW-1:WW], fld};
    endfunction

    wire q_lru = tag_q[TW-1];

    // ---- the processor's request of the tick before: in S_CHECK, the same (see timing)
    reg         we_q;
    reg         through_q;
    // Is the processor's address in the write-through region? (a tick early)
    wire through_now = (cpu_addr[22:4] >= WT_FROM[22:4]) & (cpu_addr[22:4] <= WT_TO[22:4]);
    always @(posedge clk) begin
        we_q      <= cpu_we;
        through_q <= through_now;
    end
    wire                through = through_q;

    // ---- the write-combining buffer: one line of the region, pending (see above)
    reg         wc_valid;
    reg [22:4]  wc_addr;
    reg [127:0] wc_line;
    reg [15:0]  wc_mask;               // the bytes of it that were written
    reg [9:0]   wc_timer;              // ticks left until it must go out
    wire        wc_due   = wc_valid & ((wc_timer == 0) | blit_flush);
    assign      wc_pending = wc_valid;

    // ---- the line of the region that may be read from the cache: the last one read
    reg         rg_valid;
    reg [22:4]  rg_addr;
    wire        blit_wr  = blit_req & blit_we;      // the blitter writes: it may be old now

    // ---- in S_CHECK: what S_IDLE worked out from the early tags, kept (2026-12-20:
    // before, the tags and the addresses were compared a second time here)
    reg         ok_q;                  // the early tags were the access's own set's
    reg         m0_q, m1_q;            // way 0, way 1 holds its line (if ok_q)
    reg         same_q;                // it is the pending line
    reg         rg_q;                  // it is the region's line that may be read
    // the way a miss fills: the one holding a stale line of the region, else an empty
    // one, else the least recently used
    wire        victim   = m1_q ? 1'b1 : m0_q ? 1'b0 :
                           ~f_valid(tag_q, 1'b0) ? 1'b0 :
                           ~f_valid(tag_q, 1'b1) ? 1'b1 : q_lru;
    wire        v_dirty  = f_valid(tag_q, victim) & f_dirty(tag_q, victim);
    wire [TAG_BITS-1:0] v_tag = f_tag(tag_q, victim);

    // The bytes of the line that the processor writes, for the write-combining buffer
    wire [1:0]  word   = cpu_addr[3:2];
    wire [15:0] cpu_wb = {12'h000, cpu_be} << {word, 2'b00};

    // ================================================================ the machine
    localparam [2:0] S_CLEAR = 3'd0,    // after reset: every tag to "not valid"
                     S_IDLE  = 3'd1,    // the memories read the processor's set
                     S_CHECK = 3'd2,    // hit or miss?
                     S_EVICT = 3'd3,    // the old, dirty line goes back to the SDRAM
                     S_FILL  = 3'd4,    // the new line comes in from the SDRAM
                     S_FLUSH = 3'd5;    // the pending line goes to the SDRAM

    reg [2:0]            state;
    reg [INDEX_BITS-1:0] clear_index;
    reg                  way_q;            // the way line_q was read from
    reg                  victim_q;         // the way a miss fills

    // ---- the hit a tick early (see timing): worked out in S_IDLE with cpu_sel
    reg [INDEX_BITS-1:0] rd_q;             // the index the tag RAM read at the last edge
    reg                  rd_wr_q;          // ... and it was written at that edge,
    reg  [TW-1:0]        wd_q;             // ... with this (then it is the tags, not tag_q)
    reg                  filled_q;         // S_FILL has just brought the access's line in
    reg                  hit_q, wtw_q;     // in S_CHECK: the hit, the write-through wait
    reg                  wr_q;             // in S_CHECK: a write to the region (no hit needed)
    reg                  rdy_q;            // in S_CHECK: the access ends: a hit, or such a write
                                           // that need not wait (0 in every other state)
    // a hit rewrites its set's tag word in S_CHECK, at the edge where the tag RAM reads
    // the next access's set: the same set when the next access goes there too. What
    // the RAM gives then is not sure, so the word is the one written (wd_q).
    wire [TW-1:0]        e_word = rd_wr_q ? wd_q : tag_q;
    wire                 e_m0   = f_valid(e_word, 1'b0) & (f_tag(e_word, 1'b0) == tag);
    wire                 e_m1   = f_valid(e_word, 1'b1) & (f_tag(e_word, 1'b1) == tag);
    wire                 e_ok   = (rd_q == index);
    wire                 e_same = wc_valid & (wc_addr == cpu_addr[22:4]);   // the pending line
    wire                 e_rg   = rg_valid & (rg_addr == cpu_addr[22:4]);   // the last line read
    wire                 e_hit  = filled_q | (e_ok & (e_m0 | e_m1) & (~through_now | e_rg));
    wire                 e_wtw  = cpu_we & through_now & wc_valid & ~e_same;
    wire                 start  = (state == S_IDLE) & cpu_sel & ~wc_due;   // S_CHECK next
    // S_CHECK with the tags of another set (a wrong guess): go back to S_IDLE, which
    // reads the own set
    wire                 retry  = ~hit_q & ~ok_q;
    // a write to the region taken into the write-combining buffer
    wire                 wc_take = (state == S_CHECK) & cpu_sel & wr_q & ~wtw_q;
    // The tag RAM reads the access's own set as long as there is one that does not
    // end in this tick (S_IDLE, a retry, a write that waits, a miss with its flush,
    // eviction and fill): it comes back to S_IDLE and needs its tags there. Only when
    // no access is going on, or it ends now (cpu_ready, from registers), the guess.
    assign own_line = cpu_sel & ~cpu_ready;
    // The data RAM's way: in S_IDLE the one the early tags say holds the line (or was
    // just filled); in S_CHECK the one a miss would replace; else the one being filled
    assign rd_way   = (state == S_IDLE)  ? (filled_q ? victim_q : e_m1) :
                      (state == S_CHECK) ? victim : victim_q;

    // What goes out, held until mem_ack (2026-12-20: before, a register of its own):
    //   S_FLUSH  the pending line: nothing writes wc_line meanwhile (wc_take is S_CHECK's)
    //   S_EVICT  the old line, in line_q: the data RAM goes on reading it ({victim_q,
    //            index}), and its place is written only by the fill after it
    assign flushing = (state == S_FLUSH);
    assign out_line = flushing ? wc_line : line_q;
    assign out_be   = flushing ? wc_mask : 16'hFFFF;

    // In S_CHECK, hit_q = 1 means a hit in way_q (the own set's tags, not written
    // since); hit_q = 0 a miss if ok_q, else a guess that went wrong: try again. A write to
    // the region (wr_q) needs no hit; with one its bytes go into the cache too.
    assign cpu_ready = rdy_q;
    assign cpu_rline = line_q;
    assign cpu_rdata = (word == 2'd0) ? line_q[31:0]  : (word == 2'd1) ? line_q[63:32] :
                       (word == 2'd2) ? line_q[95:64] :                   line_q[127:96];

    // ---- the write ports
    reg                  tag_we;
    reg [3:0]            data_we;          // a bit for each word
    reg [INDEX_BITS:0]   data_wa;
    reg [INDEX_BITS-1:0] tag_wa;
    reg [31:0]           data_wd;          // the same for all four: data_we says whose it is
    reg [TW-1:0]         tag_wd;

    always @* begin
        data_we = 4'b0000;
        tag_we  = 1'b0;
        data_wa = {way_q, index};
        tag_wa  = index;
        data_wd = (state == S_FILL) ? vid_word : merged;
        tag_wd  = tag_q;
        case (state)
        S_CLEAR: begin
            tag_we = 1'b1;
            tag_wa = clear_index;
            tag_wd = 0;
        end
        S_CHECK:                           // a hit: way_q the most recent; a write hit
            if (cpu_sel & hit_q & ~wtw_q) begin   // also: the bytes in, the line dirty
                tag_wd  = f_use(tag_q, way_q,     // (clean if it goes through)
                                {1'b1, we_q ? ~through : f_dirty(tag_q, way_q), tag});
                tag_we  = we_q | (q_lru == way_q);  // a read hit: only if lru changes
                data_we = we_q ? (4'b0001 << word) : 4'b0000;
            end
        S_FILL:                            // the new line in, clean, the most recent
            begin                          // (its words as they come, the tag with the last)
                data_we = mem_rvalid ? (4'b0001 << mem_ridx) : 4'b0000;
                data_wa = {victim_q, index};
                tag_we  = mem_ack;
                tag_wd  = f_use(tag_q, victim_q, {2'b10, tag});
            end
        default: ;
        endcase
    end

    // The word written by the processor: the line's word with its bytes put in.
    // (Not with the block RAM's byte enables: that was tried on 2026-12-20, and on the
    // board the memory came out wrong. Whole words only.)
    wire [31:0] merged = {cpu_be[3] ? cpu_wdata[31:24] : cpu_rdata[31:24],
                          cpu_be[2] ? cpu_wdata[23:16] : cpu_rdata[23:16],
                          cpu_be[1] ? cpu_wdata[15:8]  : cpu_rdata[15:8],
                          cpu_be[0] ? cpu_wdata[7:0]   : cpu_rdata[7:0]};

    // the data RAM: one block for each word of the line, way w of set s at {w, s}
    genvar g;
    generate
        for (g = 0; g < 4; g = g + 1) begin : data
            (* no_rw_check *) reg [31:0] ram [0:2*SETS-1];
            reg [31:0] q;
            always @(posedge clk) begin
                if (data_we[g]) ram[data_wa] <= data_wd;
                q <= ram[{rd_way, index}];
            end
            assign line_q[32*g +: 32] = q;
        end
    endgenerate

    always @(posedge clk) begin
        if (tag_we)  tag_ram[tag_wa]   <= tag_wd;
    end

    always @(posedge clk) begin
        rd_q      <= rd_index;
        rd_wr_q   <= tag_we & (tag_wa == rd_index);
        wd_q      <= tag_wd;
        hit_q     <= start & e_hit;
        wtw_q     <= start & e_wtw;
        wr_q      <= start & cpu_we & through_now;
        rdy_q     <= start & ~reset & (e_hit | (cpu_we & through_now)) & ~e_wtw;
        way_q     <= rd_way;
        filled_q  <= (state == S_FILL) & mem_ack;
        ok_q      <= e_ok;
        m0_q      <= e_m0;
        m1_q      <= e_m1;
        same_q    <= e_same;
        rg_q      <= e_rg;
    end

    // ---- the write-combining buffer's bytes: the processor's go in as they come; a
    // byte not written (wc_mask 0) holds something old, and never goes out
    integer k;
    always @(posedge clk)
        for (k = 0; k < 16; k = k + 1)
            if (wc_take && cpu_wb[k])
                wc_line[8*k +: 8] <= cpu_wdata[8*k[1:0] +: 8];

    // ---- the line of the region that may be read: set by its fill; gone when the
    // blitter writes, or when a write to it did not go into the cache
    always @(posedge clk) begin
        if ((state == S_FILL) & mem_ack & through)
            rg_addr <= cpu_addr[22:4];
        if (reset | blit_wr | (wc_take & ~hit_q & rg_q))
            rg_valid <= 1'b0;
        else if ((state == S_FILL) & mem_ack & through)
            rg_valid <= 1'b1;
    end

    // ---- the states
    always @(posedge clk) begin
        if (reset) begin
            state       <= S_CLEAR;
            clear_index <= 0;
            mem_req     <= 1'b0;
            mem_we      <= 1'b0;
            wc_valid    <= 1'b0;
            wc_timer    <= 0;
            victim_q    <= 1'b0;
        end else begin
            if (wc_valid && wc_timer != 0)
                wc_timer <= wc_timer - 1'b1;

            case (state)
            S_CLEAR: begin
                clear_index <= clear_index + 1'b1;
                if (clear_index == SETS - 1)
                    state <= S_IDLE;
            end
            S_IDLE:
                if (wc_due) begin              // the pending line has waited long enough
                    mem_req    <= 1'b1;
                    mem_we     <= 1'b1;
                    mem_addr   <= wc_addr;
                    state      <= S_FLUSH;
                end else if (cpu_sel)
                    state <= S_CHECK;
            S_CHECK:
                if (!cpu_sel)
                    state <= S_IDLE;           // the processor gave up
                else if (wc_take) begin        // a write in the region: into the buffer
                    wc_addr  <= cpu_addr[22:4];
                    wc_mask  <= (wc_valid ? wc_mask : 16'h0000) | cpu_wb;
                    wc_valid <= 1'b1;
                    if (!wc_valid)
                        wc_timer <= WC_TICKS;
                    state    <= S_IDLE;
                end else if (~wr_q & (hit_q | retry))
                    state <= S_IDLE;           // done, or the early tags were the wrong
                                               // ones: again
                else if (wr_q | same_q) begin  // another line pending, or a read of the
                    mem_req    <= 1'b1;        // pending one: it goes out first, then
                    mem_we     <= 1'b1;        // again
                    mem_addr   <= wc_addr;
                    state      <= S_FLUSH;
                end else begin                 // a miss: into way victim
                    victim_q <= victim;
                    if (v_dirty) begin         // its line is read at this edge (rd_way)
                        mem_req  <= 1'b1;      // (line_q has it from the next tick on)
                        mem_we   <= 1'b1;
                        mem_addr <= {v_tag, index};
                        state    <= S_EVICT;
                    end else begin
                        mem_req  <= 1'b1;
                        mem_we   <= 1'b0;
                        mem_addr <= {tag, index};
                        state    <= S_FILL;
                    end
                end
            S_EVICT:
                if (mem_ack) begin             // the old line is out; now read the new one
                    mem_we   <= 1'b0;
                    mem_addr <= {tag, index};
                    state    <= S_FILL;
                end
            S_FILL:
                if (mem_ack) begin             // the line is written into the memories in
                    mem_req <= 1'b0;           // this tick; read it again, as a hit
                    state   <= S_IDLE;
                end
            S_FLUSH:
                if (mem_ack) begin             // the pending line is out; the access (if
                    mem_req  <= 1'b0;          // any) starts again
                    wc_valid <= 1'b0;
                    state    <= S_IDLE;
                end
            default:
                state <= S_IDLE;
            endcase
        end
    end
endmodule
