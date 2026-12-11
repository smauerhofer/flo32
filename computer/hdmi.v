// hdmi.v: the picture as HDMI, with the sound in it; or as DVI, as before.
//
//   The three TMDS encoders (the book's tmds.v) make the codes of the pixels and of
//   the control periods. With hdmi_on (the sound's CTRL.HDMI, ../audio/audio.v) this
//   adds what HDMI has and DVI does not:
//
//   - before each line of pixels a video preamble (8 pixels of control codes with
//     CTL0 = 1) and a video guard band (2 fixed codes);
//   - in the horizontal blank of every line a data island: a preamble (CTL0 = CTL2 = 1),
//     a guard band, one or two packets of 32 pixels, a guard band. Its characters are
//     TERC4 codes, 4 bits each: on channel 0 HSYNC, VSYNC, a bit of the packet's
//     header and a 0 in the island's first pixel; on channels 1 and 2 two bits of each
//     of the packet's four subpackets.
//
//   A packet: a header of 3 bytes and 4 subpackets of 7 bytes, each with a BCH byte
//   (x^8 + x^7 + x^6 + 1), the bits sent the lowest first. The packets sent:
//
//     audio sample    every line that has samples: up to 4, stereo (left and right),
//                     16 bits in the top of 24, IEC 60958 with its channel status
//                     (48 kHz, 16 bits, channel 1 left, 2 right)
//     clock (ACR)     every 32nd line (984 a second): N = 6144, CTS = 25,200, so the
//                     sink makes 128 * 48 kHz from the 25.2 MHz pixel clock
//     AVI InfoFrame   line 500 of each frame: RGB, full range, 4:3, VIC 1 (640 x 480)
//     audio InfoFrame line 502: PCM, 2 channels
//
//   The line, in pixels of the picture as it comes out (9 behind the raster: x - 9):
//     0 .. 639     pixels
//     640 .. 651   control                    (640: the samples are taken)
//     652 .. 659   data island preamble
//     660 .. 661   guard band
//     662 ..       1 or 2 packets (32 each)
//     then         guard band (2), control (at least 62)
//     790 .. 797   video preamble             (when the next line has pixels)
//     798 .. 799   video guard band
//
//   The samples: hdmi.v toggles tick 48,000 times a second (every 525 pixels: 25.2 MHz
//   / 48 kHz exactly); audio.v makes a stereo sample for each (right in bits 31..16,
//   left in 15..0) and toggles sample_new with it.
//   They wait here in a queue of 8 until their line's blank. hdmi_on is taken at the
//   start of the vertical blank, so a frame is all HDMI or all DVI.
//
//   Without hdmi_on the codes are exactly the book's: DVI.

module hdmi #(
    parameter DELAY = 9                 // the video unit's delay behind the raster
) (
    input  wire        clk,             // the pixel clock, 25.2 MHz
    input  wire [9:0]  x,               // the raster (not delayed)
    input  wire [9:0]  y,
    input  wire [7:0]  red,             // the picture, DELAY ticks behind the raster
    input  wire [7:0]  green,
    input  wire [7:0]  blue,
    input  wire        visible,
    input  wire        hsync,
    input  wire        vsync,

    // ---- the sound (../audio/audio.v, on the processor's clock)
    input  wire        hdmi_on,         // CTRL.HDMI
    output reg         tick = 0,        // toggles: a sample is due
    input  wire [31:0] sample,          // right 31..16, left 15..0
    input  wire        sample_new,      // toggles with each new sample

    output wire [9:0]  code_blue,       // channel 0
    output wire [9:0]  code_green,      // channel 1
    output wire [9:0]  code_red         // channel 2
);
    // ================================================================ where we are
    wire       wrap = (x < DELAY);
    wire [9:0] px   = wrap ? x + (10'd800 - DELAY) : x - DELAY;
    wire [9:0] py   = wrap ? ((y == 10'd0) ? 10'd524 : y - 10'd1) : y;

    // ================================================================ HDMI or DVI
    reg [1:0] on_sync = 2'b00;
    reg       mode    = 1'b0;           // 1: HDMI
    always @(posedge clk) begin
        on_sync <= {on_sync[0], hdmi_on};
        if (px == 10'd0 && py == 10'd480)
            mode <= on_sync[1];
    end

    // ================================================================ the samples
    reg [9:0] tick_count = 0;
    always @(posedge clk) begin
        if (tick_count == 10'd524) begin
            tick_count <= 0;
            tick       <= ~tick;
        end else
            tick_count <= tick_count + 10'd1;
    end

    reg  [2:0]  new_sync = 3'b000;
    wire        arrived  = new_sync[2] ^ new_sync[1];
    reg  [31:0] queue [0:7];
    reg  [2:0]  q_in = 0, q_out = 0;
    reg  [3:0]  used = 0;

    wire        take_now = mode && (px == 10'd640);
    wire [2:0]  takes    = !take_now ? 3'd0 : (used > 4'd4) ? 3'd4 : used[2:0];
    wire        put      = arrived & mode & (used - takes != 4'd8);

    // the samples of this line, and their frames in the IEC 60958 block of 192
    reg  [31:0] smp [0:3];
    reg  [3:0]  present = 0;
    reg  [7:0]  frame0  = 0;            // the frame of smp[0]
    reg  [7:0]  frame_next = 0;         // the frame of the next sample

    always @(posedge clk) begin
        new_sync <= {new_sync[1:0], sample_new};
        if (!mode) begin
            q_in  <= 0;
            q_out <= 0;
            used  <= 0;
        end else begin
            if (put) begin
                queue[q_in] <= sample;
                q_in        <= q_in + 3'd1;
            end
            q_out <= q_out + takes;
            used  <= used + put - takes;
        end
        if (take_now) begin
            smp[0] <= queue[q_out];
            smp[1] <= queue[q_out + 3'd1];
            smp[2] <= queue[q_out + 3'd2];
            smp[3] <= queue[q_out + 3'd3];
            present    <= (takes == 3'd0) ? 4'b0000 : (takes == 3'd1) ? 4'b0001 :
                          (takes == 3'd2) ? 4'b0011 : (takes == 3'd3) ? 4'b0111 : 4'b1111;
            frame0     <= frame_next;
            frame_next <= (frame_next + takes >= 8'd192) ? frame_next + takes - 8'd192
                                                         : frame_next + takes;
        end
    end

    // ================================================================ the packets
    localparam T_NONE = 3'd0, T_AUDIO = 3'd1, T_ACR = 3'd2, T_AVI = 3'd3, T_AIF = 3'd4;

    // chosen at 640 for the line's island
    reg  [2:0] type0 = T_NONE, type1 = T_NONE;
    reg  [1:0] packets = 0;             // 0, 1 or 2
    wire [2:0] other = (py[4:0] == 5'd0) ? T_ACR :
                       (py == 10'd500)   ? T_AVI :
                       (py == 10'd502)   ? T_AIF : T_NONE;
    always @(posedge clk) begin
        if (px == 10'd640) begin
            if (!mode) begin
                type0   <= T_NONE;
                type1   <= T_NONE;
                packets <= 0;
            end else if (takes != 3'd0) begin
                type0   <= T_AUDIO;
                type1   <= other;
                packets <= (other == T_NONE) ? 2'd1 : 2'd2;
            end else begin
                type0   <= other;
                type1   <= T_NONE;
                packets <= (other == T_NONE) ? 2'd0 : 2'd1;
            end
        end
    end

    // The channel status: bit f of the block for frame f (the rest 0)
    //   byte 0  $04  consumer, PCM, no copyright asserted, no pre-emphasis
    //   byte 2  $10  left: channel 1; $20 right: channel 2
    //   byte 3  $02  48 kHz
    //   byte 4  $02  16 bits (of at most 20)
    localparam [39:0] STATUS_L = 40'h02_02_10_00_04;
    localparam [39:0] STATUS_R = 40'h02_02_20_00_04;

    function [7:0] frame_of(input [7:0] f0, input [1:0] j);
        reg [8:0] f;
        begin
            f = f0 + j;
            frame_of = (f >= 9'd192) ? f - 9'd192 : f[7:0];
        end
    endfunction

    // one subpacket of the audio packet: s = {right, left}
    function [55:0] audio_sub(input [31:0] s, input [7:0] f, input here);
        reg cl, cr, pl, pr;
        begin
            cl = (f < 8'd40) ? STATUS_L[f] : 1'b0;
            cr = (f < 8'd40) ? STATUS_R[f] : 1'b0;
            pl = ^s[15:0]  ^ cl;        // even parity over sample, V, U, C
            pr = ^s[31:16] ^ cr;
            audio_sub = here ? {pr, cr, 2'b00, pl, cl, 2'b00,
                                s[31:16], 8'h00, s[15:0], 8'h00} : 56'd0;
        end
    endfunction

    // the packet of a type: header (HB2, HB1, HB0) and the four subpackets
    reg [23:0] hdr  [0:1];
    reg [55:0] sub0 [0:1];
    reg [55:0] sub1 [0:1];
    reg [55:0] sub2 [0:1];
    reg [55:0] sub3 [0:1];

    // ACR: SB0 0, SB1..3 CTS, SB4..6 N, each big-endian (the highest byte first)
    localparam [19:0] CTS = 20'd25200, N = 20'd6144;
    localparam [55:0] ACR_SUB = {N[7:0], N[15:8], 4'd0, N[19:16],
                                 CTS[7:0], CTS[15:8], 4'd0, CTS[19:16], 8'd0};
    // AVI InfoFrame: type $82, version 2, 13 bytes. PB0 the checksum ($4E: the sum of
    // HB0..HB2 and all PB is 0), PB1 $00 RGB, PB2 $18 4:3, PB3 $08 full range, PB4 1
    localparam [55:0] AVI_SUB0 = {8'h00, 8'h00, 8'h01, 8'h08, 8'h18, 8'h00, 8'h4E};
    // audio InfoFrame: type $84, version 1, 10 bytes. PB0 the checksum ($70), PB1 $01:
    // 2 channels, the rest from the stream
    localparam [55:0] AIF_SUB0 = {8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h01, 8'h70};

    integer k;
    always @* begin
        for (k = 0; k < 2; k = k + 1) begin
            hdr[k]  = 24'd0;
            sub0[k] = 56'd0;
            sub1[k] = 56'd0;
            sub2[k] = 56'd0;
            sub3[k] = 56'd0;
            case (k == 0 ? type0 : type1)
                T_AUDIO: begin
                    // HB1: layout 0, the samples present; HB2: B (a block starts), flat 0
                    hdr[k]  = {frame_of(frame0, 2'd3) == 8'd0 && present[3],
                               frame_of(frame0, 2'd2) == 8'd0 && present[2],
                               frame_of(frame0, 2'd1) == 8'd0 && present[1],
                               frame_of(frame0, 2'd0) == 8'd0 && present[0],
                               4'b0000, 4'b0000, present, 8'h02};
                    sub0[k] = audio_sub(smp[0], frame_of(frame0, 2'd0), present[0]);
                    sub1[k] = audio_sub(smp[1], frame_of(frame0, 2'd1), present[1]);
                    sub2[k] = audio_sub(smp[2], frame_of(frame0, 2'd2), present[2]);
                    sub3[k] = audio_sub(smp[3], frame_of(frame0, 2'd3), present[3]);
                end
                T_ACR: begin
                    hdr[k]  = 24'h00_00_01;
                    sub0[k] = ACR_SUB;
                    sub1[k] = ACR_SUB;
                    sub2[k] = ACR_SUB;
                    sub3[k] = ACR_SUB;
                end
                T_AVI: begin
                    hdr[k]  = 24'h0D_02_82;
                    sub0[k] = AVI_SUB0;
                end
                T_AIF: begin
                    hdr[k]  = 24'h0A_01_84;
                    sub0[k] = AIF_SUB0;
                end
                default: ;
            endcase
        end
    end

    // ================================================================ BCH
    // The ECC byte: the bits go in the lowest first.
    function [7:0] ecc24(input [23:0] d);
        integer b;
        reg [7:0] e;
        begin
            e = 8'd0;
            for (b = 0; b < 24; b = b + 1)
                e = (e >> 1) ^ ((e[0] ^ d[b]) ? 8'b1000_0011 : 8'd0);
            ecc24 = e;
        end
    endfunction

    function [7:0] ecc56(input [55:0] d);
        integer b;
        reg [7:0] e;
        begin
            e = 8'd0;
            for (b = 0; b < 56; b = b + 1)
                e = (e >> 1) ^ ((e[0] ^ d[b]) ? 8'b1000_0011 : 8'd0);
            ecc56 = e;
        end
    endfunction

    // ================================================================ the island
    wire [9:0] isl   = px - 10'd662;                 // pixels into the packets
    wire       which = isl[5];                       // the first packet or the second
    wire [4:0] bit_n = isl[4:0];                     // the pixel of the packet: 0 .. 31
    wire [9:0] isl_end = 10'd662 + {packets, 5'd0};  // after the packets

    wire island    = mode && packets != 2'd0;
    wire isl_pre   = island && px >= 10'd652 && px < 10'd660;
    wire isl_guard = island && (px == 10'd660 || px == 10'd661 ||
                                px == isl_end || px == isl_end + 10'd1);
    wire isl_data  = island && px >= 10'd662 && px < isl_end;

    wire next_has_pixels = (py == 10'd524) || (py < 10'd479);
    wire vid_pre   = mode && next_has_pixels && px >= 10'd790 && px < 10'd798;
    wire vid_guard = mode && next_has_pixels && px >= 10'd798;

    // the packet being sent, with its BCH bytes
    wire [31:0] h_bits  = {ecc24(hdr[which]),  hdr[which]};
    wire [63:0] s0_bits = {ecc56(sub0[which]), sub0[which]};
    wire [63:0] s1_bits = {ecc56(sub1[which]), sub1[which]};
    wire [63:0] s2_bits = {ecc56(sub2[which]), sub2[which]};
    wire [63:0] s3_bits = {ecc56(sub3[which]), sub3[which]};
    wire [5:0]  even    = {bit_n, 1'b0};
    wire [5:0]  odd     = {bit_n, 1'b1};

    wire first = (px == 10'd662);
    wire [3:0] d0 = {~first, h_bits[bit_n], vsync, hsync};
    wire [3:0] d1 = {s3_bits[even], s2_bits[even], s1_bits[even], s0_bits[even]};
    wire [3:0] d2 = {s3_bits[odd],  s2_bits[odd],  s1_bits[odd],  s0_bits[odd]};

    // TERC4: 4 bits in 10, bit 0 sent first
    function [9:0] terc4(input [3:0] d);
        case (d)
            4'h0: terc4 = 10'b1010011100;
            4'h1: terc4 = 10'b1001100011;
            4'h2: terc4 = 10'b1011100100;
            4'h3: terc4 = 10'b1011100010;
            4'h4: terc4 = 10'b0101110001;
            4'h5: terc4 = 10'b0100011110;
            4'h6: terc4 = 10'b0110001110;
            4'h7: terc4 = 10'b0100111100;
            4'h8: terc4 = 10'b1011001100;
            4'h9: terc4 = 10'b0100111001;
            4'hA: terc4 = 10'b0110011100;
            4'hB: terc4 = 10'b1011000110;
            4'hC: terc4 = 10'b1010001110;
            4'hD: terc4 = 10'b1001110001;
            4'hE: terc4 = 10'b0101100011;
            4'hF: terc4 = 10'b1011000011;
        endcase
    endfunction

    // ================================================================ the codes
    // The preambles are control codes: the encoders make them, from CTL0..CTL3.
    wire [1:0] ctl_green = (vid_pre | isl_pre) ? 2'b01 : 2'b00;  // CTL1, CTL0
    wire [1:0] ctl_red   = isl_pre             ? 2'b01 : 2'b00;  // CTL3, CTL2

    wire [9:0] enc_blue, enc_green, enc_red;

    tmds blue_encoder (
        .clk(clk), .data(blue), .control({vsync, hsync}), .visible(visible),
        .code(enc_blue)
    );
    tmds green_encoder (
        .clk(clk), .data(green), .control(ctl_green), .visible(visible),
        .code(enc_green)
    );
    tmds red_encoder (
        .clk(clk), .data(red), .control(ctl_red), .visible(visible),
        .code(enc_red)
    );

    // The guard bands and the island's TERC4 codes take the encoders' place, in the
    // same tick (the encoders' codes are registers too).
    reg       own = 1'b0;
    reg [9:0] own_blue = 0, own_green = 0, own_red = 0;
    always @(posedge clk) begin
        own <= vid_guard | isl_guard | isl_data;
        if (vid_guard) begin
            own_blue  <= 10'b1011001100;
            own_green <= 10'b0100110011;
            own_red   <= 10'b1011001100;
        end else if (isl_guard) begin
            own_blue  <= terc4({2'b11, vsync, hsync});
            own_green <= 10'b0100110011;
            own_red   <= 10'b0100110011;
        end else begin
            own_blue  <= terc4(d0);
            own_green <= terc4(d1);
            own_red   <= terc4(d2);
        end
    end

    assign code_blue  = own ? own_blue  : enc_blue;
    assign code_green = own ? own_green : enc_green;
    assign code_red   = own ? own_red   : enc_red;
endmodule
