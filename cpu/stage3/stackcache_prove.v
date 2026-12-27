// stackcache_prove.v: the proof of stackcache.v (make prove), for yosys's sat.
//
//   Not a simulation: k_addr is any one address, kept, and the stores are anything. mem
//   is the word memory holds there, as far as it is known. The proof by induction shows
//   that ok is always 1:
//     - a hit on k_addr gives mem, only when mem is known, and never while a store to
//       it is in stage 4 (mem has that one's word a tick later);
//     - the slot that holds k_addr's word holds mem (what the induction needs), and the
//       copy of its tag agrees with the tag.
//   As k_addr can be every address, that holds for all of them.

module stackcache_prove (
    input  wire        clk,
    input  wire        reset,
    input  wire [31:2] any_addr,
    input  wire [31:2] l_addr,
    input  wire        s_en,
    input  wire        s_alloc,         // 1: a whole word
    input  wire [3:0]  s_be,            // s_alloc = 0: the bytes stored
    input  wire [31:2] s_addr,
    input  wire [31:0] s_data,
    output wire        ok,
    output wire        hit
);
    wire [31:0] data, v_word;
    wire        v_valid;
    wire [16:0] v_tag;
    wire [7:0]  v_part;
    wire [3:0]  ks;                     // k_addr's slot
    reg         started = 1'b0;         // k_addr is picked in the first tick, before any store
    stackcache dut (.clk(clk), .reset(reset), .l_addr(l_addr), .hit(hit), .data(data),
        .s_en(started & s_en), .s_alloc(s_alloc), .s_addr(s_addr), .s_data(s_data),
        .v_slot(ks), .v_valid(v_valid), .v_tag(v_tag), .v_part(v_part), .v_word(v_word));

    reg  [31:2] k_addr;
    reg  [31:0] mem;
    reg         known = 1'b0;           // a stack store has written the word
    always @(posedge clk) begin
        started <= 1'b1;
        if (!started) k_addr <= any_addr;
        if (started & s_en & (s_addr == k_addr)) begin
            if (s_alloc) begin
                mem   <= s_data;
                known <= 1'b1;
            end else begin
                if (s_be[0]) mem[7:0]   <= s_data[7:0];
                if (s_be[1]) mem[15:8]  <= s_data[15:8];
                if (s_be[2]) mem[23:16] <= s_data[23:16];
                if (s_be[3]) mem[31:24] <= s_data[31:24];
            end
        end
    end

    assign ks = {k_addr[5] ^ k_addr[10], k_addr[4] ^ k_addr[9], k_addr[3:2]};
    wire holds    = v_valid & (v_tag == k_addr[22:6]) & (k_addr[31:23] == 9'd0);
    wire in_s     = started & s_en & (s_addr == k_addr);    // a store to it is in stage 4 now
    wire ok_hit   = !(hit & (l_addr == k_addr)) | (known & !in_s & (data == mem));
    wire ok_slot  = !holds | (known & (v_word == mem));
    wire ok_part  = !v_valid | (v_part == v_tag[7:0]);
    wire ok_first = started | !v_valid;   // empty until then
    assign ok = ok_hit & ok_slot & ok_part & ok_first;
endmodule
