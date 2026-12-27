// stackcache.v: the stack cache of the flo32 processor, in stage 3 (execute).
//
//   It keeps the 16 words the stack instructions stored last, so that a pop finds its
//   word in execute already and goes on like an instruction without a load: no bus, no
//   tick of waiting in stage 4, no load-use wait (2026-12-26). Without it every load
//   waits at least 1 tick, a cache hit too, and most loads of FORTH are pops.
//
// ---------------------------------------------------------------- the lookup, in execute
// l_addr is the address of the load in execute. hit = 1: data is the word there, as
// every older instruction left it. execute.v then sends the load to stage 4 as an
// instruction with a result (x_load = 0, x_result = data). hit = 0: the load goes to
// memory as before.
//
// ---------------------------------------------------------------- the store, in stage 4
// s_* is the store in stage 4 (x_*: it has taken effect). It is not kept from memory:
// every store goes there too, so an entry can be thrown away at any time.
//   - a word stored by a stack instruction (s_alloc: a push, ENTER, a word to PSP, RSP,
//     FP or LSP + n) goes into its slot;
//   - any other store (a byte, a halfword, !) empties the slot if it may hold that
//     word. "May": only bits 13..6 of the address are compared, with a second copy of
//     that part of the tag. So a store elsewhere rarely empties a slot, and never
//     leaves an old word in one.
// While a store holds in stage 4 it does the same again, which changes nothing.
// A store in stage 4 is written at the edge, so a load of its slot in the same tick
// (DUP, then +) is no hit: it goes to stage 4, where the store buffer answers it.
//
// ---------------------------------------------------------------- the slot
// Bits 5..2 of the address, with bits 10 and 9 mixed into the upper two. FORTH's four
// stacks all start at the end of a 64-byte block (../../forth/memory.md: FFC, BFC, DFC,
// 3FC): by bits 5..2 alone their tops would share the slots and throw each other out.
// So each starts in a quarter of its own.
//
// ---------------------------------------------------------------- what is never in it
// Only the SDRAM below 0x780000 (NC_FROM: address bits 22..19 all 1 are left out). Above it
// is the screen's region, which the blitter writes without the processor. The block RAM
// and the I/O are left out too.
//
// The words and tags are in LUT RAM (RAM16SDP4: 16 deep), the valid bits in registers
// (reset empties the cache).
//
// Proved with yosys (make prove in this folder, stackcache_prove.v): for every address
// and every sequence of stores, a hit gives the word stored last.

module stackcache (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    // the load in execute
    input  wire [31:2] l_addr,
    output wire        hit,
    output wire [31:0] data,

    // the store in stage 4
    input  wire        s_en,           // there is one
    input  wire        s_alloc,        // a whole word, by a stack instruction
    input  wire [31:2] s_addr,
    input  wire [31:0] s_data
`ifdef STACKC_PROVE
    // one slot, for the proof only
    , input  wire [3:0]  v_slot
    , output wire        v_valid
    , output wire [16:0] v_tag
    , output wire [7:0]  v_part
    , output wire [31:0] v_word
`endif
);
    function [3:0] slot(input [10:2] a);
        slot = {a[5] ^ a[10], a[4] ^ a[9], a[3:2]};
    endfunction

    (* ram_style = "distributed" *) reg [31:0] words [0:15];
    (* ram_style = "distributed" *) reg [16:0] tags  [0:15];    // address bits 22..6
    (* ram_style = "distributed" *) reg [7:0]  part  [0:15];    // bits 13..6 again, for the store
    reg  [15:0] valid;
    initial valid = 16'h0;

    wire [3:0] ls = slot(l_addr[10:2]);
    wire [3:0] ss = slot(s_addr[10:2]);

    // ---- the store
    wire keep  = s_alloc & (s_addr[31:23] == 9'd0) & (s_addr[22:19] != 4'hF);
    wire write = s_en & keep;
    wire drop  = s_en & !keep & (part[ss] == s_addr[13:6]);

    always @(posedge clk)
        if (write) begin
            words[ss] <= s_data;
            tags[ss]  <= s_addr[22:6];
            part[ss]  <= s_addr[13:6];
        end

    always @(posedge clk)
        if (reset)      valid     <= 16'h0;
        else if (write) valid[ss] <= 1'b1;
        else if (drop)  valid[ss] <= 1'b0;

    // ---- the load
    assign data = words[ls];
    assign hit  = valid[ls] & (tags[ls] == l_addr[22:6]) & (l_addr[31:23] == 9'd0) &
                  !(s_en & (ss == ls));

`ifdef STACKC_PROVE
    assign v_valid = valid[v_slot];
    assign v_tag   = tags[v_slot];
    assign v_part  = part[v_slot];
    assign v_word  = words[v_slot];
`endif
endmodule
