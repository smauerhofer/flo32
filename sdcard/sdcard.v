// sdcard.v: the microSD card of the flo32 computer, in SPI mode, as an I/O device.
//
//   The card is driven by software: this module only moves bytes. It sends a byte (or
//   four) on MOSI and takes in the byte (or four) that comes back on MISO at the same
//   time, and it holds the card's chip select. Everything else - the reset to SPI mode,
//   CMD0, CMD8, ACMD41, reading and writing 512-byte blocks, the CRCs - is up to the
//   program, which keeps the hardware small and lets the protocol be fixed in software.
//
//   Nothing in it is particular to the card: it is a plain SPI master (mode 0). The
//   computer uses it for the board's SPI flash too (../computer/computer.v, at
//   0xFFFF_0500, with the flash's pins): one engine for two devices (spi2, see "two
//   devices, one engine" below); `sdcard` is the same engine with one device.
//
// ---------------------------------------------------------------- the card's pins
//   In SPI mode the card uses four of its six lines (Tang Nano 20K pins):
//
//     sd_clk    83   CLK     the clock, from us
//     sd_mosi   82   CMD     data to the card
//     sd_miso   84   DAT0    data from the card
//     sd_cs_n   81   DAT3    chip select, active low
//
//   DAT1 (85) and DAT2 (80) are not used in SPI mode. See sdcard.cst.
//
// ---------------------------------------------------------------- the registers
//   Four 32-bit registers, picked by io_addr[3:2] (the I/O decoder gives io_sel):
//
//     +0  DATA    write: send the byte in bits 7..0
//                 read:  the byte received during the last transfer (bits 7..0)
//     +4  DATA32  write: send four bytes, bits 31..24 first
//                 read:  the last four bytes received, the first one in bits 31..24
//     +8  CTRL    bit  0     CS: 1 selects the card (sd_cs_n = 0)
//                 bits 15..8 DIV: SCLK = clk / (2 * (DIV + 1))
//                 bit  16    BUSY (read only): a transfer is running
//                 bit  17    CRCERR (read only, the card only, 0 for the flash): the CRC16
//                            of what came in since the last write to CTRL is not 0
//                 after reset: CS = 0, DIV = DIV_INIT
//     +12 DATA32LE as DATA32, the other way round (little-endian, as the processor
//                 keeps words in memory):
//                 write: send four bytes, bits 7..0 first
//                 read:  the last four bytes received, the first one in bits 7..0
//
//   Every access to DATA, DATA32 and DATA32LE, and a write to CTRL, waits (io_ready
//   stays 0) while a transfer runs. So a program never polls BUSY: it writes DATA and
//   reads DATA, and the read comes back when the byte is in. Two writes in a row are
//   fine too: the second waits for the first. A read of CTRL is answered at once.
//
//   Reading a block of 512 bytes is 128 times "write DATA32 0xFFFFFFFF, read DATA32";
//   with DATA32LE each word read can be stored as it is: the bytes land in memory in
//   the order they came.
//
// ---------------------------------------------------------------- the CRC of a block
//   (2027-01-01) The card sends a CRC16 (x^16 + x^12 + x^5 + 1, high bit first, from 0)
//   behind the 512 bytes of a block. Device 0 takes every bit that comes in into such a
//   CRC; a write to CTRL makes it 0. Over a block and its CRC it is 0 again. So: the
//   token $FE read, CTRL written (the same value), the 512 bytes and the two of the CRC
//   read, then CTRL's bit 17: 0, the block is right. About a dozen LUTs; the CRC itself cannot
//   be read, which would need a wider read multiplexer.
//
// ---------------------------------------------------------------- the clock
//   The card must be started at 100 to 400 kHz; afterwards up to 25 MHz. At 42 MHz
//   SCLK is 42 MHz / (2 * (DIV + 1)):
//     DIV = 52   396 kHz   (DIV_INIT, for the start)
//     DIV = 0    21 MHz    (the normal speed)
//     DIV = 1    10.5 MHz
//
//   At 63 MHz (CLK_MHZ = 63) a half of SCLK's period lasts DIV + (DIV + 2) / 2 + 1
//   ticks instead of DIV + 1, about 1.5 times as many, so a DIV gives about the same
//   SCLK as at 42 MHz and the programs (boot.s, FORTH) need not change:
//     DIV = 52   394 kHz   (80 ticks a half)
//     DIV = 0    15.75 MHz (2 ticks a half; 31.5 MHz would be too fast for the card)
//     DIV = 1    10.5 MHz  (3 ticks a half)
//   CTRL still reads back the DIV written.
//
// ---------------------------------------------------------------- the SPI mode
//   Mode 0: SCLK rests at 0, MOSI changes after a falling edge, the card changes MISO
//   after a falling edge too. A transfer starts with SCLK at 0 and MOSI already showing
//   the first bit; it ends DIV+1 ticks after the last falling edge. MOSI rests at 1 (the
//   card wants 0xFF while it is not being sent anything).
//
// ---------------------------------------------------------------- the pins are registers
//   (2026-12-12) Every pin comes straight from a flip-flop or goes straight into one:
//   SCLK, MOSI and CS from registers (sd_clk, mosi, cs_n), MISO into miso_q first. So
//   what the card sees and what we take from it does not depend on where the placer
//   puts the rest of the module, nor on a LUT between a register and the pin. (With
//   one placement, nearly 85 % of the chip full, the shifter read 0 for every byte and
//   ran some 150 times too slowly, while the boot loader still read the card: see
//   ../cpu/cpu.md, Timing.)
//
//   MISO is taken late, at the falling edge, which is still in time:
//     tick of the falling edge E:  miso_q holds MISO as it was in the tick before E,
//                                  in SCLK's high half: the bit of this clock
//     one tick after E (take):     rx takes miso_q
//   The card changes MISO only after it sees edge E on its pin, so miso_q at E is
//   still this bit; it has been stable since the falling edge before (at DIV = 0 two
//   ticks, 47 ns at 42 MHz, 63 ns at 63 MHz, against the card's 14 ns output delay). rx is complete in the tick
//   busy goes to 0, as before.
//
// ---------------------------------------------------------------- two devices, one engine
//   (2026-12-12, room on the chip.) spi2 serves two devices, 0 (the card) and 1 (the
//   flash), each with its own io_sel, io_rdata, io_ready, registers and pins: its own
//   CS, DIV, last word received (rx), and its own SCLK, MOSI and CS_N registers and
//   MISO register, so every pin still comes straight from a flip-flop. They share the
//   shifter: tx, the bit and tick counts, BUSY. A transfer belongs to one of them
//   (owner): its SCLK and MOSI move, the other's rest (SCLK 0, MOSI 1). An access that
//   would wait for its own transfer waits for the other's too (a read of CTRL still
//   answers at once); CTRL's BUSY bit is the device's own transfer. The flash and the
//   card are never used at the same moment, so nothing waits in practice. Before: two
//   copies of the whole master, about 150 LUT+ALU more.
//
// ---------------------------------------------------------------- handshake
//   The cache's handshake (see membus.v): io_sel and the rest are held until io_ready
//   is 1; that tick ends the access, and io_rdata is valid in it. io_ready is a register:
//   an access takes at least two ticks.

module sdcard #(
    parameter [7:0] DIV_INIT = 8'd52,             // 396 kHz at 42 MHz (394 kHz at 63)
    parameter       CLK_MHZ  = 42                 // 63: the halves 1.5 times as long (above)
) (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    // ---- the I/O bus
    input  wire        io_sel,
    input  wire        io_we,
    input  wire [3:0]  io_be,          // not used: every write is taken whole
    input  wire [3:2]  io_addr,
    input  wire [31:0] io_wdata,
    output wire [31:0] io_rdata,
    output wire        io_ready,

    // ---- the card
    output wire        sd_clk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs_n
);
    // one device: spi2 with device 1 never selected
    spi2 #(.DIV_INIT0(DIV_INIT), .STRETCH0(CLK_MHZ == 63)) one (
        .clk(clk), .reset(reset),
        .io_we(io_we), .io_be(io_be), .io_addr(io_addr), .io_wdata(io_wdata),
        .sel0(io_sel), .rdata0(io_rdata), .ready0(io_ready),
        .clk0(sd_clk), .mosi0(sd_mosi), .miso0(sd_miso), .cs_n0(sd_cs_n),
        .sel1(1'b0), .rdata1(), .ready1(),
        .clk1(), .mosi1(), .miso1(1'b1), .cs_n1()
    );
endmodule

// Two devices, one engine (see above).
module spi2 #(
    parameter [7:0] DIV_INIT0 = 8'd52,            // device 0's DIV after reset
    parameter [7:0] DIV_INIT1 = 8'd0,             // device 1's
    parameter       STRETCH0  = 0,                // 1: device 0's halves 1.5 times as long
    parameter       STRETCH1  = 0                 //    (at 63 MHz, see the clock)
) (
    input  wire        clk,
    input  wire        reset,          // synchronous, active high

    // ---- the I/O bus: the request is the same for both, each has its own sel
    input  wire        io_we,
    input  wire [3:0]  io_be,          // not used: every write is taken whole
    input  wire [3:2]  io_addr,
    input  wire [31:0] io_wdata,

    input  wire        sel0,
    output reg  [31:0] rdata0,
    output reg         ready0,
    input  wire        sel1,
    output reg  [31:0] rdata1,
    output reg         ready1,

    // ---- the pins
    output reg         clk0,
    output reg         mosi0,
    input  wire        miso0,
    output reg         cs_n0,
    output reg         clk1,
    output reg         mosi1,
    input  wire        miso1,
    output reg         cs_n1
);
    localparam R_DATA = 2'd0, R_DATA32 = 2'd1, R_CTRL = 2'd2, R_DATA32LE = 2'd3;

    // ================================================================ the registers
    reg        cs0, cs1;
    reg [7:0]  div0, div1;
    reg [31:0] rx0, rx1;               // bits come in at bit 0: each device's own

    // ================================================================ the shifter
    reg        busy;
    reg        owner;                  // the device whose transfer it is
    reg [5:0]  bits;                   // bits still to go: 8 or 32 at the start
    reg [8:0]  count;                  // ticks in this half of the SCLK period
    reg [8:0]  half;                   // the last tick of a half: DIV, or more (STRETCH)
    reg [31:0] tx;                     // the bit going out is tx[31]
    reg        sclk;                   // the owner's SCLK, as its pin register has it

    reg        miso_q0, miso_q1;       // MISO, taken every tick
    reg        take;                   // a falling edge was in the last tick: rx takes MISO

    // device 0: the CRC16 of the bits that came in since the last write to CTRL
    reg [15:0] crc;

    always @(posedge clk) begin
        miso_q0 <= miso0;
        miso_q1 <= miso1;
    end

    // ================================================================ the bus
    // An access waits while a transfer runs (either device's), except a read of CTRL.
    wire waits   = busy & ~(io_addr == R_CTRL & ~io_we);
    wire commit0 = sel0 & ready0;
    wire commit1 = sel1 & ready1;
    wire start0  = commit0 & io_we & (io_addr != R_CTRL);
    wire start1  = commit1 & io_we & (io_addr != R_CTRL);
    wire start   = start0 | start1;    // never both: one sel at a time
    wire ctrl0   = commit0 & io_we & (io_addr == R_CTRL);
    wire ctrl1   = commit1 & io_we & (io_addr == R_CTRL);

    function [31:0] read(input [1:0] a, input [31:0] rx, input e, input b, input [7:0] d, input c);
        case (a)
            R_DATA:   read = {24'd0, rx[7:0]};
            R_DATA32: read = rx;
            R_CTRL:   read = {14'd0, e, b, d, 7'd0, c};
            default:  read = {rx[7:0], rx[15:8], rx[23:16], rx[31:24]};
        endcase
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            ready0 <= 0;  rdata0 <= 0;
            ready1 <= 0;  rdata1 <= 0;
        end else begin
            ready0 <= sel0 & ~ready0 & ~waits;
            ready1 <= sel1 & ~ready1 & ~waits;
            rdata0 <= read(io_addr, rx0, crc != 0, busy & ~owner, div0, cs0);
            rdata1 <= read(io_addr, rx1, 1'b0, busy &  owner, div1, cs1);
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            cs0 <= 0;  cs_n0 <= 1;  div0 <= DIV_INIT0;
            cs1 <= 0;  cs_n1 <= 1;  div1 <= DIV_INIT1;
        end else begin
            if (ctrl0) begin cs0 <= io_wdata[0]; cs_n0 <= ~io_wdata[0]; div0 <= io_wdata[15:8]; end
            if (ctrl1) begin cs1 <= io_wdata[0]; cs_n1 <= ~io_wdata[0]; div1 <= io_wdata[15:8]; end
        end
    end

    wire fb = crc[15] ^ miso_q0;
    always @(posedge clk)
        if (reset | ctrl0)
            crc <= 0;
        else if (take & ~owner)            // as rx0
            crc <= {crc[14:12], crc[11] ^ fb, crc[10:5], crc[4] ^ fb, crc[3:0], fb};

    // the length of a half for the transfer that starts (DIV does not change while it
    // runs: a write of CTRL waits)
    wire [7:0] d_new = start1 ? div1 : div0;
    wire       s_new = start1 ? STRETCH1 : STRETCH0;

    // ================================================================ the transfer
    // a ready was only given while busy was 0, and only start makes busy 1: so a
    // transfer never starts while another runs.
    wire       first = (io_addr == R_DATA) ? io_wdata[7] :
                       (io_addr == R_DATA32) ? io_wdata[31] : io_wdata[7];
    reg        mosi_n;                 // the owner's MOSI at the next edge
    reg        sclk_n;                 // its SCLK
    reg        move;                   // the owner's pins change at this edge

    always @* begin
        move   = 1'b0;
        mosi_n = 1'b1;
        sclk_n = 1'b0;
        if (start) begin
            move = 1'b1;  mosi_n = first;  sclk_n = 1'b0;
        end else if (busy && count == half) begin
            move = 1'b1;
            if (bits == 0)  begin mosi_n = 1'b1;    sclk_n = 1'b0; end   // the end
            else if (!sclk) begin mosi_n = tx[31];  sclk_n = 1'b1; end   // rising edge
            else            begin mosi_n = tx[30];  sclk_n = 1'b0; end   // falling edge
        end
    end
    wire to1 = start ? start1 : owner;  // whose pins move

    always @(posedge clk) begin
        if (reset) begin
            busy  <= 0;
            owner <= 0;
            sclk  <= 0;
            clk0  <= 0;  mosi0 <= 1;
            clk1  <= 0;  mosi1 <= 1;
            bits  <= 0;
            count <= 0;
            half  <= 0;
            tx    <= 32'hFFFF_FFFF;
            rx0   <= 0;
            rx1   <= 0;
            take  <= 0;
        end else begin
            take <= 0;
            if (take) begin                        // the bit of the last falling edge
                if (owner) rx1 <= {rx1[30:0], miso_q1};
                else       rx0 <= {rx0[30:0], miso_q0};
            end
            if (move) begin
                sclk <= sclk_n;
                if (to1) begin clk1 <= sclk_n; mosi1 <= mosi_n; end
                else     begin clk0 <= sclk_n; mosi0 <= mosi_n; end
            end
            if (start) begin
                busy  <= 1;
                owner <= start1;
                count <= 0;
                half  <= s_new ? {1'b0, d_new} + ({1'b0, d_new} + 9'd2) / 2 : {1'b0, d_new};
                if (io_addr == R_DATA) begin
                    bits <= 6'd8;
                    tx   <= {io_wdata[7:0], 24'hFF_FFFF};
                end else if (io_addr == R_DATA32) begin
                    bits <= 6'd32;
                    tx   <= io_wdata;
                end else begin                     // DATA32LE: bits 7..0 first
                    bits <= 6'd32;
                    tx   <= {io_wdata[7:0], io_wdata[15:8], io_wdata[23:16], io_wdata[31:24]};
                end
            end else if (busy) begin
                if (count != half)
                    count <= count + 9'd1;
                else begin
                    count <= 0;
                    if (bits == 0)                 // the last low half is over
                        busy <= 0;
                    else if (sclk) begin           // falling edge: MISO taken (next
                        take <= 1;                 // tick), the next bit out
                        tx   <= {tx[30:0], 1'b1};
                        bits <= bits - 6'd1;
                    end
                end
            end
        end
    end
endmodule
