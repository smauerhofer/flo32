// video.v: a 640 x 480 video unit: 60 rows x 80 columns of 8 x 8 cells, two layers,
// text and graphics, both in the SDRAM. Each cell says itself, in its text word, which
// of the two it shows and which is in front.
//
//   The text layer:     a character a cell. Each is a 32-bit word:
//                         byte 0   the character's code
//                         byte 1   bits 3..0 the font (of FONTS fonts in the font
//                                  RAM; FONT_BITS of them count), bits 5..4 the LAYER
//                                  (below), bit 6 FLASH: its ink and paper swap places
//                                  while blinking characters are shown (a cursor),
//                                  bit 7 BLINK: the character blinks
//                         byte 2   the paper color (0 - 255)
//                         byte 3   the ink color   (0 - 255)
//   The graphics layer: 640 x 480 pixels, 1 byte each: a color (0 - 255).
//
//   Both take their colors from the same palette of 256 entries: 24 bits of color and
//   8 bits of alpha. The sprites (sprites.v) are in front of both, always.
//
// LAYER (bits 13..12 of the word): what the cell's 8 x 8 pixels show, front to back:
//   0   the text alone                    ink, paper
//   1   the graphics alone                pixel, solid whatever its alpha
//   2   the graphics over the text        pixel, mixed with the ink or the paper
//   3   the ink over the graphics         ink, or the pixel mixed with the paper
//
// ALPHA (bits 31..24 of a pixel's palette entry): how much of the pixel shows where the
// text is behind it, in LAYER 2 and 3: 0 nothing (transparent), 255 all of it (solid):
//     shown = behind + (pixel - behind) * a / 256,  a = alpha + alpha[7]: 0 .. 256
// for red, green and blue each. The alpha of the ink, the paper and the sprites does not
// count, they are solid. At the start color 0 has alpha 0, 1 - 15 are blacks of
// 17 - 255 (shadows), all others have 255 (tools/make_palette.py).
//
//   A word with LAYER 0 is plain text: a character written the usual way shows. A
//   blinking character of LAYER 3 that is hidden lets the graphics through; a flashing
//   one changes its color, ink and paper, not its shape.
//
// ---------------------------------------------------------------- the screen
// Two registers say where the text and the pixels are in the SDRAM (byte addresses,
// 0 - 0x7FFFFF, taken as multiples of 16: their low 4 bits do not count):
//
//   text:    60 rows of 80 words, 320 bytes a row (19,200 bytes in all)
//            the character of row r, column c:   text_base + r*320 + c*4
//   pixels:  480 lines of 640 bytes (307,200 bytes in all)
//            pixel (x, y):                       pixel_base + y*640 + x
//            (row r has lines 8r - 8r+7)
//
// Every cell has both its character and its pixels, whatever it shows: the places
// count up the same whatever the LAYERs are, so changing one moves nothing. The LAYER
// belongs to the character: it moves with the text (the text window's scroll, another
// text_base), the pixels do not.
//
// ---------------------------------------------------------------- the text window
// A band of rows, TOP to TOP + ROWS - 1, whose text goes round by OFFSET rows: row r
// of the band shows the text of row TOP + (r - TOP + OFFSET) mod ROWS. Scrolling the
// band up one row is OFFSET + 1 (round) and its new last row made blank: 80 words
// written instead of all the band's rows copied. The rows outside the band show their
// own text (a status line, say), and the pixels never move. ROWS = 0 (after the FPGA
// is loaded): no band, every row its own text.
//
// The SDRAM must have what the processor wrote, not the cache only: text and pixels
// must be in the cache's write-through region (0x780000 - 0x7FFFFF by default,
// 512 KB). The default bases are 0x780000 (text) and 0x790000 (pixels).
//
// ---------------------------------------------------------------- the fetch
// Block memory of 512 words of 32 bits, in two halves, one for the even and one for
// the odd lines and rows. Each half has a line of pixels (160 words) and a row of
// text (80 words). While the display draws from one half, the other is filled for
// what comes next: at the start of each line (x = 0) the display asks for the line
// after it.
//   - its row's text (320 bytes), if it is the first line of a row
//   - its pixels (640 bytes), if a cell of its row has a LAYER other than 0: known
//     when the row's text is in, for the row's 8 lines (row_pixels)
// So a row of plain text costs no pixels, and nothing has to be told apart from the
// text itself.
// Both come as row bursts of the SDRAM controller: the row of the SDRAM is opened
// once and a 32-bit word comes in every tick. A burst stays in one kilobyte of the
// SDRAM, so 320 or 640 bytes take one or two bursts. At 100 MHz a line's pixels
// take about 180 ticks, its text about 100, of the 3,175 ticks of a line (31.75 us).
//
// ---------------------------------------------------------------- processor side
// A 32-bit bus on the processor's clock, cpu_clk, which is also the clock of the
// cache and the SDRAM. Addresses are 18 bits, byte addresses of words: bits 1..0 do
// not count. cpu_be has a bit for each byte of the word, bit 0 for bits 7..0 (the
// byte at address 4n, little-endian); a write writes the bytes whose bits are 1, a
// read returns the whole word.
//
//   0x20000 -           font RAM: FONTS fonts of 2,048 bytes (0x20000 + 2048*f
//                       for font f): 8 bytes for each of 256 characters, the top
//                       row first, bit 7 the pixel on the left. A word holds 4 rows:
//                       the top row of a character in bits 7..0 of its first word.
//   0x30020             text_base   (bits 31..23 are kept but do not count)
//   0x30024             pixel_base
//   0x30028             IRQ_LINE    bits 9..0: the line (0 - 524) of the line interrupt
//   0x3002C             IRQ_CTRL    bit 0 LIE: the line interrupt on
//                                   bit 1 FIE: the frame interrupt on
//                                   bit 2 EVERY: the line interrupt on every line, not
//                                         only IRQ_LINE
//   0x30030             IRQ_STATUS  read: bit 0 LINE, bit 1 FRAME: the interrupts that
//                                   happened (whether on or not); write: a 1 clears
//                                   that bit
//   0x30034             LINE        read: the line of the last line interrupt (or the
//                                   last line, with EVERY)
//   0x30038             SCROLL      the text window: bits 5..0 TOP (0 - 59), bits
//                                   13..8 ROWS (0 - 60, TOP + ROWS at most 60; 0: no
//                                   window), bits 21..16 OFFSET (0 - ROWS-1); read
//                                   and write. It counts for the next row the fetch
//                                   reads, as text_base does.
//   0x3003C             BLINK       bits 5..0 RATE: the frames a blinking character
//                                   is shown, and then the frames it is hidden (30
//                                   after the FPGA is loaded: once a second at 60
//                                   frames; 0: blinking characters are always shown);
//                                   bit 8 HIDDEN (read only): 1 while they are hidden.
//                                   A hidden character is drawn all in its paper
//                                   color, and its ink counts for no collision. A
//                                   FLASH character is drawn inverted while HIDDEN
//                                   is 0 and as it is while HIDDEN is 1: with RATE 0
//                                   it stays inverted. Its collisions are its ink's,
//                                   whichever way it is drawn.
//                                   HIDDEN changes in the vertical blank only.
//   0x30040 - 0x3004F   the sprites' registers: SPR_CTRL, SPR_STATUS, SS_COLL,
//                       SB_COLL (sprites.v)
//   0x30400 - 0x307FF   palette: 256 words, 0xAABBGGRR: red in bits 7..0, green in
//                       15..8, blue in 23..16, alpha in 31..24. Write only (reads give 0: the display
//                       reads the palette in every tick).
//   0x30800 - 0x308FF   the sprite table: 32 sprites, POS and LOOK (sprites.v)
//   0x34000 - 0x35FFF   the sprites' patterns: 32 of 16 x 16 bytes (sprites.v)
//
// The handshake: the processor sets cpu_sel, cpu_we, cpu_be, cpu_addr and cpu_wdata
// and holds them until cpu_ready is 1. That tick ends the access; for a read,
// cpu_rdata is valid during it.
//   - a write, anywhere:                       cpu_ready at once, in the same tick
//   - a read of a register:                    cpu_ready at once, in the same tick
//   - a read of the font RAM:                  cpu_ready a few ticks later
// The font RAM has a single read port, and the display needs it. The display reads
// it in 1 of the 8 ticks of every 8-pixel cell; a read of the processor takes another.
// The request crosses to the pixel clock and the answer comes back, through two
// flip-flops each way.
//
// ---------------------------------------------------------------- interrupts
// Two of them, each with a flag that holds it until the handler clears it (a write of
// 1 to its bit of IRQ_STATUS), so each is a level for the interrupt controller:
//
//   the line interrupt   at the end of the visible pixels (x = 640) of line IRQ_LINE,
//                        or of every line with EVERY: the horizontal blank follows,
//                        160 pixel ticks (6.35 us, 266 ticks of a 42 MHz processor)
//                        in which the handler can change the palette or a base
//                        for the next line (a raster split)
//   the frame interrupt  at the end of the visible pixels of line 479: the vertical
//                        blank follows, 45 lines (1.43 ms) in which to change the
//                        layout with no frame drawn half one way, half the other
//
//   irq_line  = LINE & LIE     irq_frame = FRAME & FIE     (on cpu_clk)
//
// The sprites' collision interrupt (sprites.v: SSIE, SBIE) is ORed into irq_line: a
// handler of vector 16 looks at both (IRQ_STATUS and SPR_STATUS).
//
// The events happen on the pixel clock and cross to cpu_clk through a toggle and two
// flip-flops each, as the jobs of the fetch do; IRQ_LINE and EVERY go the other way
// and are best set in the line before they are to count.
//
// The registers live on cpu_clk. A base that changes while a frame is drawn takes
// effect at once; a character or its LAYER written shows from the next time the display
// reads its row. So change the layout during the vertical blank if you want no frame
// to be drawn half one way, half the other.
//
// ---------------------------------------------------------------- the SDRAM side
// mem_req, mem_addr, mem_count, mem_word, mem_valid and mem_ack, on cpu_clk, go to
// the cache's video port and through it to the SDRAM controller, which serves them
// ahead of the cache (see sdram.v, "the row burst"). mem_req, mem_addr and mem_count
// are held until mem_ack; a word comes in each tick mem_valid is 1, mem_ack with the
// last one.
//
// ---------------------------------------------------------------- display side
// The same ports as the book's display.v, fed by its raster. The picture comes out
// 10 ticks after the raster: 8 for the reads of a cell (the cell is fetched during
// one cell and shown during the next), 1 for the palette and 1 for the mixing. (The
// HDMI encoder must know: DELAY in ../computer/computer.v.) The sprites (sprites.v)
// put their color number in place of the text's or the graphics' just before the
// palette, so they add no tick. The three *_delayed outputs are delayed to match, so
// the encoders downstream need no change.
//
// Block memory: 1 block for the line buffer, 2 for the palette (the same twice: the
// pixel's color and the one behind it are read in the same tick), 1 for each font; more
// for the sprites (sprites.v). The files that fill them at the start hold words, one a
// line, in hex: fonts (512 words a font), palette (256 words, AABBGGRR). The mixing
// takes 3 of the chip's multipliers.

module video #(
    parameter FONT_BITS    = 2,              // FONTS = 2^FONT_BITS fonts, at most 16
    parameter FONT_FILE    = "fonts.hex",    // initial contents of the font RAM
    parameter PALETTE_FILE = "palette.hex",  // initial palette: 256 words, AABBGGRR
    parameter [31:0] TEXT_BASE   = 32'h780000,  // initial text_base
    parameter [31:0] PIXEL_BASE  = 32'h790000   // initial pixel_base
) (
    // The display, on the pixel clock
    input  wire       clk,
    input  wire [9:0] x,
    input  wire [9:0] y,
    input  wire       visible,
    input  wire       hsync,
    input  wire       vsync,
    output wire [7:0] red,
    output wire [7:0] green,
    output wire [7:0] blue,
    output wire       visible_delayed,
    output wire       hsync_delayed,
    output wire       vsync_delayed,

    // The processor, on its own clock
    input  wire        cpu_clk,
    input  wire        cpu_sel,
    input  wire        cpu_we,
    input  wire [3:0]  cpu_be,
    input  wire [17:0] cpu_addr,
    input  wire [31:0] cpu_wdata,
    output wire [31:0] cpu_rdata,
    output wire        cpu_ready,
    output wire        irq_line,        // the line interrupt (a level, on cpu_clk)
    output wire        irq_frame,       // the frame interrupt

    // The SDRAM, through the cache's video port, on cpu_clk
    output reg          mem_req,
    output wire [22:4]  mem_addr,
    output wire [6:0]   mem_count,
    input  wire [31:0]  mem_word,
    input  wire         mem_valid,
    input  wire         mem_ack
);
    localparam FONT_BYTES = 2048 << FONT_BITS;
    localparam FW         = 9 + FONT_BITS;      // word address bits of the font RAM

    // ================================================================ memories
    // The two written by the processor are words, written a byte at a time where
    // cpu_be says so (one block each, with the block's byte enables).
    reg [31:0] linebuf [0:511];     // {half, word}: words 0-159 pixels, 160-239 text
    reg [31:0] font    [0:(FONT_BYTES/4)-1];
    reg [31:0] palette [0:255];     // 0xAABBGGRR

    initial begin
        if (FONT_FILE != "")    $readmemh(FONT_FILE, font);
        if (PALETTE_FILE != "") $readmemh(PALETTE_FILE, palette);
    end

    // ================================================================ processor side
    wire is_font = (cpu_addr[17:16] == 2'b10) & (cpu_addr[15:0] < FONT_BYTES);
    wire is_regs = (cpu_addr[17:12] == 6'h30);                   // 0x30000 - 0x30FFF
    wire write   = cpu_sel & cpu_we;

    wire at_bases   = is_regs & (cpu_addr[15:3]  == 13'h0004);   // 0x30020, 0x30024
    wire at_irq     = is_regs & (cpu_addr[15:4]  == 12'h003)     // 0x30030 - 0x3003F,
                    | is_regs & (cpu_addr[15:3]  == 13'h0005);   // 0x30028, 0x3002C
    wire at_palette = is_regs & (cpu_addr[15:10] == 6'b000001);  // 0x30400 - 0x307FF

    // ---- writes: straight into the write ports, on cpu_clk, a byte where cpu_be is 1
    // (each block has its own loop variable: one shared by all of them would be a
    // register driven from four processes)
    always @(posedge cpu_clk) begin : w_font
        integer i;
        for (i = 0; i < 4; i = i + 1)
            if (write & is_font & cpu_be[i])
                font[cpu_addr[FW+1:2]][8*i +: 8] <= cpu_wdata[8*i +: 8];
    end

    always @(posedge cpu_clk) begin : w_palette
        integer i;
        for (i = 0; i < 4; i = i + 1)
            if (write & at_palette & cpu_be[i])
                palette[cpu_addr[9:2]][8*i +: 8] <= cpu_wdata[8*i +: 8];
    end

    // ---- the registers
    reg [31:0] text_base   = TEXT_BASE;
    reg [31:0] pixel_base  = PIXEL_BASE;

    always @(posedge cpu_clk) begin : w_bases
        integer i;
        for (i = 0; i < 4; i = i + 1)
            if (write & at_bases & cpu_be[i]) begin
                if (cpu_addr[2]) pixel_base[8*i +: 8] <= cpu_wdata[8*i +: 8];
                else             text_base[8*i +: 8]  <= cpu_wdata[8*i +: 8];
            end
    end

    // ---- the interrupts' registers
    reg  [9:0]  irq_y     = 10'd0;          // IRQ_LINE
    reg  [2:0]  irq_ctrl  = 3'd0;           // EVERY, FIE, LIE
    reg  [1:0]  irq_flags = 2'd0;           // FRAME, LINE
    reg         line_toggle = 0, frame_toggle = 0;   // clk: an event
    reg  [9:0]  line_y = 10'd0;             // clk: the line of the last line event
    reg  [2:0]  line_sync = 0, frame_sync = 0;       // cpu_clk: two flip-flops, and the one before

    wire        line_event  = line_sync[2]  != line_sync[1];
    wire        frame_event = frame_sync[2] != frame_sync[1];
    wire [5:0]  irq_reg     = cpu_addr[7:2];          // 10 IRQ_LINE, 11 IRQ_CTRL, 12 IRQ_STATUS, 13 LINE, 14 SCROLL, 15 BLINK

    // ---- the text window (SCROLL)
    reg  [5:0]  scroll_top    = 6'd0;
    reg  [5:0]  scroll_rows   = 6'd0;
    reg  [5:0]  scroll_offset = 6'd0;

    always @(posedge cpu_clk) begin
        if (write & at_irq & (irq_reg == 6'd14)) begin
            if (cpu_be[0]) scroll_top    <= cpu_wdata[5:0];
            if (cpu_be[1]) scroll_rows   <= cpu_wdata[13:8];
            if (cpu_be[2]) scroll_offset <= cpu_wdata[21:16];
        end
    end

    // ---- blinking (BLINK): counted in frames, on cpu_clk; the frame event comes at the
    // end of line 479, so HIDDEN changes in the vertical blank
    reg  [5:0]  blink_rate   = 6'd30;
    reg  [5:0]  blink_count  = 6'd0;
    reg         blink_hidden = 0;

    always @(posedge cpu_clk) begin
        if (write & at_irq & (irq_reg == 6'd15) & cpu_be[0]) begin
            blink_rate  <= cpu_wdata[5:0];
            blink_count <= 6'd0;
            if (cpu_wdata[5:0] == 6'd0) blink_hidden <= 0;
        end else if (frame_event) begin
            if (blink_rate == 6'd0) begin
                blink_count  <= 6'd0;
                blink_hidden <= 0;
            end else if (blink_count >= blink_rate - 6'd1) begin
                blink_count  <= 6'd0;
                blink_hidden <= ~blink_hidden;
            end else
                blink_count  <= blink_count + 6'd1;
        end
    end

    always @(posedge cpu_clk) begin
        line_sync  <= {line_sync[1:0],  line_toggle};
        frame_sync <= {frame_sync[1:0], frame_toggle};
        if (write & at_irq & cpu_be[0]) case (irq_reg)
            6'd10: irq_y[7:0] <= cpu_wdata[7:0];
            6'd11: irq_ctrl   <= cpu_wdata[2:0];
            default: ;
        endcase
        if (write & at_irq & cpu_be[1] & (irq_reg == 6'd10)) irq_y[9:8] <= cpu_wdata[9:8];
        // the flags: set by an event, cleared by a 1 written; an event wins
        irq_flags <= (irq_flags & ~((write & at_irq & cpu_be[0] & (irq_reg == 6'd12)) ? cpu_wdata[1:0] : 2'b00))
                   | {frame_event, line_event};
    end

    wire   spr_irq;
    assign irq_line  = (irq_flags[0] & irq_ctrl[0]) | spr_irq;
    assign irq_frame = irq_flags[1] & irq_ctrl[1];

    reg [31:0] irq_value;
    always @*
        case (irq_reg)
            6'd10:   irq_value = {22'h0, irq_y};
            6'd11:   irq_value = {29'h0, irq_ctrl};
            6'd12:   irq_value = {30'h0, irq_flags};
            6'd13:   irq_value = {22'h0, line_y};    // steady for a line after its event
            6'd14:   irq_value = {10'h0, scroll_offset, 2'b0, scroll_rows, 2'b0, scroll_top};
            6'd15:   irq_value = {23'h0, blink_hidden, 2'b0, blink_rate};
            default: irq_value = 32'h0;
        endcase

    wire [31:0] regs_value = at_bases ? (cpu_addr[2] ? pixel_base : text_base) :
                             at_irq   ? irq_value : 32'h0;

    // ---- reads of the font RAM: a request crosses to the pixel clock
    // Toggle handshake: the processor side flips request; the display side, once it
    // has the word, flips answer to match. Each crosses through two flip-flops.
    localparam IDLE = 2'd0, ASKED = 2'd1, DONE = 2'd2;
    reg  [1:0]    state = IDLE;
    reg           request = 0;          // cpu_clk
    reg  [FW-1:0] read_address = 0;     // cpu_clk, a word address, steady while asked
    reg  [1:0]    answer_sync = 0;      // the answer, brought over to cpu_clk
    reg  [31:0]   read_value = 0;       // cpu_clk
    reg           answer = 0;           // clk
    reg  [31:0]   answer_value = 0;     // clk, steady once answer has flipped

    wire ram_read = cpu_sel & ~cpu_we & is_font;

    always @(posedge cpu_clk) begin
        answer_sync <= {answer_sync[0], answer};
        case (state)
            IDLE: if (ram_read) begin
                read_address <= cpu_addr[FW+1:2];
                request      <= ~request;
                state        <= ASKED;
            end
            ASKED: if (answer_sync[1] == request) begin
                read_value <= answer_value;
                state      <= DONE;
            end
            default: state <= IDLE;     // DONE: cpu_ready is 1 for this one tick
        endcase
    end

    // A read of an address where nothing is answers 0 at once. The sprites answer for
    // their own addresses (spr_hit).
    wire        spr_hit, spr_ready;
    wire [31:0] spr_rdata;
    wire nothing_there = ~(is_font | is_regs);
    assign cpu_ready = spr_hit ? spr_ready
                     : cpu_sel & (cpu_we | is_regs | nothing_there | (state == DONE));
    assign cpu_rdata = spr_hit ? spr_rdata
                     : is_regs ? regs_value : nothing_there ? 32'h0 : read_value;

    // ================================================================ the fetch
    // On cpu_clk. The display hands over a job at the start of each line: the line
    // that comes next. If it is the first of its row, the row's text is read, and its
    // words say whether the row's lines need their pixels (row_pixels). The job's field
    // is steady for a whole line after job_toggle flips, so only
    // job_toggle needs the two flip-flops.
    reg       job_toggle = 0;           // clk
    reg [8:0] job_y      = 0;           // clk: the line

    reg  [1:0]  job_sync = 0;           // cpu_clk
    reg         job_seen = 0;
    reg         busy     = 0;
    reg         f_text   = 0;           // the text is coming in (else the pixels)
    reg         row_pixels = 0;         // a cell of the row has a LAYER other than 0
    reg  [8:0]  f_y      = 0;
    reg  [22:4] f_addr   = 0;           // the next unit of 16 bytes to ask for
    reg  [6:0]  f_left   = 0;           // units still to ask for
    reg  [8:0]  f_write  = 0;           // where the next word goes in the buffer

    // Where things start, in units of 16 bytes:
    //   the text of row r:   text_base  + m*20     (320 bytes a row; m: the row of
    //                        text that row r shows, the text window)
    //   the pixels of line y: pixel_base + y*40     (640 bytes a line)
    wire [5:0]  job_row     = job_y[8:3];
    wire [6:0]  win_end     = {1'b0, scroll_top} + {1'b0, scroll_rows};
    wire        in_window   = (job_row >= scroll_top) & ({1'b0, job_row} < win_end);
    wire [6:0]  win_moved   = {1'b0, job_row} + {1'b0, scroll_offset};
    wire [6:0]  win_row     = (win_moved >= win_end) ? win_moved - {1'b0, scroll_rows} : win_moved;
    wire [5:0]  text_row    = in_window ? win_row[5:0] : job_row;
    wire [22:4] text_start  = text_base[22:4]  + {text_row, 4'b0} + {text_row, 2'b0};
    wire [22:4] pixel_start = pixel_base[22:4] + {f_y, 5'b0} + {f_y, 3'b0};

    // A burst stays in its kilobyte: at most the units up to its end.
    wire [6:0]  room = 7'd64 - {1'b0, f_addr[9:4]};
    assign mem_addr  = f_addr;
    assign mem_count = (f_left < room) ? f_left : room;

    // This word of the text, or one before it, asks for the pixels (the last word comes
    // in the tick of mem_ack).
    wire        any_pixels = row_pixels | (mem_valid & (mem_word[13:12] != 2'b00));

    initial mem_req = 0;

    always @(posedge cpu_clk) begin
        job_sync <= {job_sync[0], job_toggle};

        if (mem_valid) f_write <= f_write + 9'd1;

        if (!busy) begin
            if (job_sync[1] != job_seen) begin
                job_seen <= job_sync[1];
                f_y      <= job_y;
                if (job_y[2:0] == 3'd0) begin       // a new row: its text first
                    busy       <= 1;
                    mem_req    <= 1;
                    f_text     <= 1;
                    row_pixels <= 0;
                    f_addr     <= text_start;
                    f_left     <= 7'd20;
                    f_write    <= {job_row[0], 8'd160};
                end else if (row_pixels) begin      // the pixels only
                    busy       <= 1;
                    mem_req    <= 1;
                    f_text     <= 0;
                    f_addr     <= pixel_base[22:4] + {job_y, 5'b0} + {job_y, 3'b0};
                    f_left     <= 7'd40;
                    f_write    <= {job_y[0], 8'd0};
                end
            end
        end else begin
            if (f_text) row_pixels <= any_pixels;
            if (mem_ack) begin
                if (f_left != mem_count) begin      // the rest of this part
                    f_addr <= f_addr + mem_count;
                    f_left <= f_left - mem_count;
                end else if (f_text & any_pixels) begin   // the text is in; now the pixels
                    f_text  <= 0;
                    f_addr  <= pixel_start;
                    f_left  <= 7'd40;
                    f_write <= {f_y[0], 8'd0};
                end else begin                      // the job is done
                    busy    <= 0;
                    mem_req <= 0;
                end
            end
        end
    end

    always @(posedge cpu_clk)
        if (mem_valid) linebuf[f_write] <= mem_word;

    // ================================================================ display side
    // The display works in cells of 8 pixels across. During the 8 ticks of one cell
    // it fetches what that cell needs, and during the 8 ticks of the next cell it
    // shows it, one pixel a tick through the palette.
    //
    //   phase 0: ask the line buffer for the character
    //   phase 1: ask for pixels 0-3; the character arrives
    //   phase 2: ask for pixels 4-7, and the font RAM for the character's row; pixels
    //            0-3 arrive
    //   phase 3: the row of the font and pixels 4-7 arrive
    //   phase 4: ask for the processor's byte of the font, if it wants one
    //   phase 5: the processor's byte arrives
    //   phase 7: what was fetched moves to the registers shown during the next cell

    reg [1:0]  request_sync = 0;
    always @(posedge clk) request_sync <= {request_sync[0], request};
    wire processor_waits = (request_sync[1] != answer);

    // HIDDEN, brought over to the pixel clock (it changes in the vertical blank)
    reg [1:0]  blink_sync = 0;
    always @(posedge clk) blink_sync <= {blink_sync[0], blink_hidden};

    wire [2:0] phase  = x[2:0];
    wire [6:0] column = x[9:3];                 // 0 to 99; 0 to 79 are visible
    wire [5:0] row    = y[8:3];                 // 0 to 59 visible
    wire [2:0] line   = y[2:0];

    wire        cpu_turn = (phase == 3'd4);     // the font RAM's read port: the processor's

    // ---- the job for the next line, handed over at x = 0
    wire [9:0]  next_y = (y == 10'd524) ? 10'd0 : y + 10'd1;

    always @(posedge clk)
        if (x == 10'd0 && next_y < 10'd480) begin
            job_y      <= next_y[8:0];
            job_toggle <= ~job_toggle;
        end

    // ---- the interrupts' events, at the end of a line's visible pixels
    always @(posedge clk)
        if (x == 10'd640) begin
            if (irq_ctrl[2] | (y == irq_y)) begin
                line_toggle <= ~line_toggle;
                line_y      <= y;
            end
            if (y == 10'd479) frame_toggle <= ~frame_toggle;
        end

    // ---- reading the line buffer and the font
    // A line of pixels is in the half of its line, a row of text in the half of its row.
    // (A row without pixels has old ones there: no cell of it shows them.)
    wire [8:0] buf_a = (phase == 3'd0) ? {row[0], 8'd160 + {1'b0, column}}
                                       : {y[0],   column, phase == 3'd2};
    reg  [31:0] buf_q;
    always @(posedge clk) buf_q <= linebuf[buf_a];

    reg  [31:0]   char_word = 0;                     // the character's word
    // A word of the font holds 4 rows of a character: the row of 'line' is its byte
    // line[1:0].
    wire [FW-1:0] font_a_video = cpu_turn ? read_address
                                                 : {char_word[8 +: FONT_BITS], char_word[7:0], line[2]};
    reg  [31:0]   font_q_video;
    always @(posedge clk) font_q_video <= font[font_a_video];
    wire [31:0]   font_shifted = font_q_video >> {line[1:0], 3'b000};

    // What is fetched for the next cell, and what is shown in this one.
    reg [31:0] next_left = 0, next_right = 0;     // pixels 0-3, 4-7
    reg [7:0]  next_font_row = 0;
    reg [63:0] shown_pixels = 0;                  // the graphics: pixel p in byte p
    reg [1:0]  shown_layer = 0;                   // the cell's LAYER
    reg [7:0]  shown_bits = 0, shown_paper = 0, shown_ink = 0;
    reg        shown_hidden = 0;                  // a blinking character, now hidden
    reg        shown_swap = 0;                    // a flashing character, now inverted
    reg        serving = 0;                       // a processor read is under way

    always @(posedge clk) begin
        case (phase)
            3'd1: char_word <= buf_q;
            3'd2: next_left <= buf_q;
            3'd3: begin next_right <= buf_q; next_font_row <= font_shifted[7:0]; end
            3'd4: serving <= processor_waits & cpu_turn;
            3'd5: if (serving) begin
                answer_value <= font_q_video;
                answer       <= ~answer;
                serving      <= 0;
            end
            3'd7: begin
                shown_pixels  <= {next_right, next_left};
                shown_bits    <= next_font_row;
                shown_paper   <= char_word[23:16];
                shown_ink     <= char_word[31:24];
                shown_hidden  <= char_word[15] & blink_sync[1];
                shown_swap    <= char_word[14] & ~blink_sync[1];
                shown_layer   <= char_word[13:12];
            end
            default: ;
        endcase
    end

    // The pixel of this tick is pixel number 'phase' of the cell before: its color
    // number now, its color out of the palette one tick later.
    wire [63:0] pixels_shifted = shown_pixels >> {phase, 3'b000};
    wire [7:0]  pixel_now      = pixels_shifted[7:0];
    wire        pixel_some     = (pixel_now != 8'h00);     // for the collisions only
    wire        bit_now        = shown_bits[3'd7 - phase] & ~shown_hidden;
    wire [7:0]  text_now       = (bit_now ^ shown_swap) ? shown_ink : shown_paper;
    // LAYER 0: the text; 1: the pixel; 2: the pixel, the text behind it; 3: the ink, or
    // the pixel, the paper behind it
    wire        pixel_front    = (shown_layer != 2'd0) & ~((shown_layer == 2'd3) & bit_now);
    wire [7:0]  bg_number      = pixel_front ? pixel_now : text_now;
    wire        bg_mixes       = pixel_front & shown_layer[1];
    // not empty, for the sprites' collisions: with graphics a pixel not 0 (a text over
    // or under them does not count), in plain text a character's ink
    wire        bg_opaque      = (shown_layer != 2'd0) ? pixel_some : bit_now;
    wire [7:0]  number;                           // with the sprites over it
    wire        sprite_here;                      // it is a sprite's: solid

    sprites sprite_unit (
        .clk(clk), .x(x), .y(y), .bg_number(bg_number), .bg_opaque(bg_opaque),
        .number(number), .sprite_here(sprite_here),
        .cpu_clk(cpu_clk), .cpu_sel(cpu_sel), .cpu_we(cpu_we), .cpu_be(cpu_be),
        .cpu_addr(cpu_addr), .cpu_wdata(cpu_wdata), .hit(spr_hit),
        .cpu_rdata(spr_rdata), .cpu_ready(spr_ready), .irq(spr_irq)
    );
    // One tick: the two colors out of the palette, the one in front and the text's.
    reg  [31:0] color;                            // 0xAABBGGRR
    reg  [31:0] behind;                           // its alpha does not count
    reg         mixes = 0;
    always @(posedge clk) begin
        color  <= palette[number];
        behind <= palette[text_now];
        mixes  <= bg_mixes & ~sprite_here;
    end

    // The next: they are mixed. alpha 0 .. 256, so that 0 and 255 are exact.
    wire [8:0]  alpha = mixes ? {1'b0, color[31:24]} + {8'd0, color[31]} : 9'd256;

    wire [23:0] mix;                              // 0xBBGGRR
    mixer mix_r (.front(color[7:0]),   .back(behind[7:0]),   .a(alpha), .y(mix[7:0]));
    mixer mix_g (.front(color[15:8]),  .back(behind[15:8]),  .a(alpha), .y(mix[15:8]));
    mixer mix_b (.front(color[23:16]), .back(behind[23:16]), .a(alpha), .y(mix[23:16]));

    reg  [23:0] mixed = 24'h0;                    // 0xBBGGRR
    always @(posedge clk) mixed <= mix;

    // The three signals of the raster, 10 ticks late.
    reg [9:0] visible_line = 0, hsync_line = 10'h3FF, vsync_line = 10'h3FF;
    always @(posedge clk) begin
        visible_line <= {visible_line[8:0], visible};
        hsync_line   <= {hsync_line[8:0],   hsync};
        vsync_line   <= {vsync_line[8:0],   vsync};
    end
    assign visible_delayed = visible_line[9];
    assign hsync_delayed   = hsync_line[9];
    assign vsync_delayed   = vsync_line[9];

    assign red   = visible_delayed ? mixed[7:0]   : 8'h00;
    assign green = visible_delayed ? mixed[15:8]  : 8'h00;
    assign blue  = visible_delayed ? mixed[23:16] : 8'h00;
endmodule

// ---------------------------------------------------------------- mixer
// y = back + (front - back) * a / 256, a 0 .. 256 (0: back, 256: front, exactly), on one
// of the GW2AR's 18 x 18 multipliers (MULT18X18), as audio.v's gain: no clock, all the
// primitive's registers bypassed (the video unit registers y).
//
// Simulation: iverilog has no model of MULT18X18, so with FLO32_SIM defined the same
// product is written as a plain multiply.
module mixer (
    input  wire [7:0] front,
    input  wire [7:0] back,
    input  wire [8:0] a,
    output wire [7:0] y
);
    wire [8:0]  difference = {1'b0, front} - {1'b0, back};     // signed, -255 .. 255
    wire [17:0] da = {{9{difference[8]}}, difference};
    wire [17:0] db = {9'd0, a};
`ifdef FLO32_SIM
    wire signed [35:0] dout = $signed(da) * $signed(db);
`else
    wire [35:0] dout;

    MULT18X18 #(
        .AREG(1'b0), .BREG(1'b0), .OUT_REG(1'b0), .PIPE_REG(1'b0),
        .ASIGN_REG(1'b0), .BSIGN_REG(1'b0), .SOA_REG(1'b0),
        .MULT_RESET_MODE("SYNC")
    ) dsp (
        .A(da), .B(db), .ASIGN(1'b1), .BSIGN(1'b1),
        .ASEL(1'b0), .BSEL(1'b0), .SIA(18'd0), .SIB(18'd0),
        .CE(1'b1), .CLK(1'b0), .RESET(1'b0),
        .DOUT(dout), .SOA(), .SOB()
    );
`endif
    assign y = back + dout[15:8];                 // the sum is always 0 .. 255
endmodule
