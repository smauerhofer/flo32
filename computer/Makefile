# The flo32 computer on the Tang Nano 20K.
#   make test       the boot loader, then the whole computer in simulation
#                   (computer_tb.v, with models of the SDRAM, the SPI flash and the
#                   microSD card): it boots an image of its own from each of the three
#   make test-iodec the I/O decoder's board registers and the buttons (iodec_tb.v)
#   make boot       only the boot loader: build/boot.hex (and boot.lst, boot.map;
#                   build/boot16.hex is the linker's, one 16-byte line per row)
#   make board      synthesize, place and route, pack: build/top.fs. The processor's
#                   clock is CPU_MHZ, 42 MHz (126 / 3); nextpnr checks it (--freq)
#   make board CPU_MHZ=63
#                   the same at 63 MHz (126 / 2): routes at 53 .. 58 MHz (December
#                   2026), too slow for now (../cpu/cpu.md, Timing). Make clean
#                   first when switching, so it is synthesized again (also for
#                   CPU_PLL, RD_LAT and RD_NEG: see top.v)
#   make board PERF=0
#                   the same without the performance counters (../cpu/perf.v: about
#                   315 LUTs and 10 of the 24 ALU54D; with them, the default since
#                   2026-12-16: 81 % of the LUTs, cpu_clk routed at 57.9 MHz; without
#                   them their registers read 0). Make clean first when switching,
#                   so it is synthesized again
#   make board BLIT=0
#                   the same without the blitter (../display/blitter.v: its registers
#                   read 0, no interrupt). Make clean first when switching
#   make board STACKC=0
#                   the same without the stack cache (../cpu/stage3/stackcache.v), to
#                   compare. Make clean first when switching
#   make board SEED=3
#                   the same with another seed of the placer (nextpnr --seed): the
#                   same design places differently, and cpu_clk's maximum moves by
#                   several MHz from seed to seed
#   make seeds      place and route with several seeds at once (SEEDS = 1 2 3 4,
#                   e.g. make seeds SEEDS="1 2 3 4 5 6"), each in build/seed_N/, and
#                   keep the one with the highest routed cpu_clk (best_seed.py: into
#                   build/top_pnr.json and build/pnr.log), then pack build/top.fs.
#                   make flash then sends that one
#   make flash      send it to the board (into its SRAM: gone after power-off)
#   make burn       write it into the board's flash (stays)
#   make os-burn    write the operating system (OS_IMG: FORTH, ../forth/build/forth.img,
#                   made there) into the board's flash at $400000, where the boot
#                   loader looks first (the bitstream at 0 stays)
#   make os-send PORT=COM4
#                   send OS_IMG over the serial port, to a boot loader that found
#                   nothing in the flash and on the card
#   make boot-serial PORT=COM4
#                   start the board again and boot OS_IMG over the serial port:
#                   loads the bitstream into the board (as make flash: that resets
#                   it), waits until the boot loader asks for the image, sends it,
#                   then shows what the board says (Ctrl-C to stop). For it the flash
#                   must hold no image at $400000 and the card slot be empty
#
# The serial port goes through boot_serial.py (pyserial: python -m pip install
# pyserial): on Windows, stty cannot put the board's port into raw mode. PORT takes
# COM4 or /dev/ttyS3 (COMn is /dev/ttyS(n-1)); no terminal may have it open.
#   make fonts-sd   build/fonts.bin: the four old fonts (../display/fonts.hex: normal,
#                   bold, italic, underlined), raw, 8 KB, for the SD card at FONT_LBA
#                   (see README.md, the fonts); build/startfonts.bin, the 4 fonts the
#                   computer starts with (Latin-1, PETSCII, PETSCII text, the book's)
#   make clean      throw away what the build made
#
# The assembler, the linker and flo32img come from ../toolchain/bin: build the
# toolchain first (see ../toolchain/README.md). Everything is built in build/, where
# the memory files (boot.hex, startfonts.hex, palette.hex) are put next to what reads
# them.

BUILD   ?= build
DEVICE   = GW2AR-LV18QN88C8/I7
FAMILY   = GW2A-18C
# the processor's clock, 42 or 63 MHz (top.v, pll.v); nextpnr checks cpu_clk at it
CPU_MHZ ?= 42
FREQ     = $(CPU_MHZ)
# 1: cpu_clk from a second rPLL (pll.v); RD_LAT / RD_NEG: when the SDRAM's data is taken
CPU_PLL ?= 0
RD_LAT  ?= 3
RD_NEG  ?= 1
PERF    ?= 1
BLIT    ?= 1
STACKC  ?= 1
# the placer's seed (make board SEED=n; empty: nextpnr's own), and the ones make seeds tries
SEED    ?=
SEEDS   ?= 1 2 3 4
PNR      = nextpnr-himbaechel --device $(DEVICE) --vopt family=$(FAMILY) \
           --vopt cst=top.cst --freq $(FREQ)
TOOLS   ?= ../toolchain/bin
AS       = $(TOOLS)/flo32as
LD       = $(TOOLS)/flo32ld
IMG      = $(TOOLS)/flo32img
# the toolchain itself (its .dll: the same on Windows and Linux): when it is built
# again (an opcode changed, ...), everything assembled with it is built again too
TOOLDEP  = $(wildcard $(TOOLS)/flo32as.dll $(TOOLS)/flo32ld.dll $(TOOLS)/Flo32.Core.dll)
# where the image goes in the flash: FLASH_IMAGE in boot.s
OS_FLASH = 0x400000
# the operating system: FORTH (make it in ../forth first)
OS_IMG  ?= ../forth/build/forth.img
PORT    ?= COM4
PYTHON  ?= python
# before the board is loaded over USB: it must not be sending (boot_serial.py, hush);
# HUSH= leaves it out
HUSH    ?= $(PYTHON) boot_serial.py --port $(PORT) --hush
# boot-serial: how long to wait for the boot loader to ask for the image (s)
WAIT    ?= 30

CPU = ../cpu/cpu.v ../cpu/irqc.v ../cpu/perf.v \
      ../cpu/stage1/fetch.v ../cpu/stage1/pc.v ../cpu/stage1/irq_sequence.v \
      ../cpu/stage2/decode.v ../cpu/stage2/decoder.v ../cpu/stage2/regfile.v \
      ../cpu/stage2/sequencer.v \
      ../cpu/stage3/execute.v ../cpu/stage3/forward.v ../cpu/stage3/alu.v \
      ../cpu/stage3/mul.v ../cpu/stage3/flags.v ../cpu/stage3/cond.v \
      ../cpu/stage3/stackregs.v ../cpu/stage3/scratch.v ../cpu/stage3/tmplh.v \
      ../cpu/stage3/stackcache.v \
      ../cpu/stage4/memaccess.v ../cpu/stage5/writeback.v
MEM = ../cpu/stage4/memsys.v ../cpu/stage4/membus.v ../cpu/stage4/bram.v \
      ../cache/cache.v ../cache/sdram.v
DEV = iodec.v ../uart/uart.v ../uart/uart_rx.v ../uart/uart_tx.v ../uart/fifo.v \
      ../sdcard/sdcard.v ../audio/audio.v ../keyboard/keyboard.v ../timer/timer.v ../rtc/i2c.v \
      ../extint/extint.v \
      ../display/video.v ../display/sprites.v ../display/blitter.v raster.v tmds.v hdmi.v \
      ../net/eth.v ../net/rmii_rx.v ../net/rmii_tx.v ../net/crc32.v
COMPUTER = computer.v $(CPU) $(MEM) $(DEV)
BOARD    = top.v pll.v serializer.v $(COMPUTER)
DATA     = $(BUILD)/boot.hex $(BUILD)/startfonts.hex $(BUILD)/palette.hex
MODELS   = ../cache/sdram_model.v flash_model.v ../sdcard/sd_model.v

all: test

# ---------------------------------------------------------------- the boot loader
boot: $(BUILD)/boot.hex

$(BUILD)/boot.o: boot.s $(TOOLDEP)
	mkdir -p $(BUILD)
	$(AS) -o $@ -l $(BUILD)/boot.lst $<

$(BUILD)/boot16.hex: $(BUILD)/boot.o boot.cfg $(TOOLDEP)
	$(LD) -C boot.cfg -o $@ -m $(BUILD)/boot.map $(BUILD)/boot.o

# the block RAM is 8 bytes wide (../cpu/stage4/bram.v): each 16-byte line of the
# linker's file becomes two rows, its low half (the last 16 digits) first
SPLIT_HEX = awk '{ sub(/\r$$/, "") } length($$0) == 32 { print substr($$0, 17, 16); \
            print substr($$0, 1, 16); next } { print }'
$(BUILD)/boot.hex: $(BUILD)/boot16.hex
	$(SPLIT_HEX) $< > $@

$(BUILD)/%.hex: ../display/%.hex
	mkdir -p $(BUILD)
	cp $< $@

# ---------------------------------------------------------------- fonts for the SD card
fonts-sd: $(BUILD)/fonts.bin $(BUILD)/startfonts.bin

$(BUILD)/%.bin: ../display/%.hex ../display/tools/font_bin.py
	mkdir -p $(BUILD)
	$(PYTHON) ../display/tools/font_bin.py $< $@

# ---------------------------------------------------------------- simulation
test: $(BUILD)/computer_tb.vvp $(DATA)
	cd $(BUILD) && vvp computer_tb.vvp

$(BUILD)/computer_tb.vvp: computer_tb.v $(COMPUTER) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s computer_tb -o $@ $^

# the I/O decoder alone: LEDS, BUTTONS, TICKS, CTRL and the buttons' interrupt
test-iodec: $(BUILD)/iodec_tb.vvp
	cd $(BUILD) && vvp iodec_tb.vvp

$(BUILD)/iodec_tb.vvp: iodec_tb.v iodec.v ../cpu/irqc.v ../cpu/perf.v
	mkdir -p $(BUILD)
	iverilog -g2005 -s iodec_tb -o $@ $^

# ---------------------------------------------------------------- the board
board: $(BUILD)/top.fs

# -nowidelut: no MUX2_LUT5 .. LUT8. The wide muxes need whole groups of LUTs in a
# fixed place; at 87 % of the LUTs the placer found none left (2026-12-03: "Unable to
# find legal placement"). Without them: 77 % of the LUTs, and it places and routes.
$(BUILD)/top.json: $(BOARD) $(DATA)
	cd $(BUILD) && yosys -q -l synth.log -p "read_verilog $(addprefix ../,$(BOARD)); \
		chparam -set PERF $(PERF) -set BLIT $(BLIT) -set STACKC $(STACKC) computer; \
		chparam -set CPU_MHZ $(CPU_MHZ) -set CPU_PLL $(CPU_PLL) \
			-set RD_LAT $(RD_LAT) -set RD_NEG $(RD_NEG) top; \
		synth_gowin -top top -nowidelut -json top.json"

$(BUILD)/top_pnr.json: $(BUILD)/top.json top.cst
	$(PNR) --json $< --write $@ $(if $(SEED),--seed $(SEED)) \
		2>&1 | tee $(BUILD)/pnr.log | grep -E "Max frequency|ERROR|Device utilisation" -A0

# several seeds at once (one nextpnr each, in the background), then the best of them
seeds: $(BUILD)/top.json top.cst
	for s in $(SEEDS); do \
		mkdir -p $(BUILD)/seed_$$s; \
		$(PNR) --json $(BUILD)/top.json --write $(BUILD)/seed_$$s/top_pnr.json --seed $$s \
			> $(BUILD)/seed_$$s/pnr.log 2>&1 & \
	done; wait
	$(PYTHON) best_seed.py $(BUILD) $(SEEDS)
	gowin_pack -d $(FAMILY) --mspi_as_gpio -o $(BUILD)/top.fs $(BUILD)/top_pnr.json

$(BUILD)/top.fs: $(BUILD)/top_pnr.json
	gowin_pack -d $(FAMILY) --mspi_as_gpio -o $@ $<

flash: $(BUILD)/top.fs
	$(HUSH)
	openFPGALoader -b tangnano20k $<

burn: $(BUILD)/top.fs
	$(HUSH)
	openFPGALoader -b tangnano20k -f $<

os-burn: $(OS_IMG)
	$(HUSH)
	openFPGALoader -b tangnano20k --external-flash -o $(OS_FLASH) --file-type bin $<

os-send: $(OS_IMG)
	$(PYTHON) boot_serial.py --port $(PORT) --image $< --send-only

# The port is opened before the bitstream goes in, so nothing the board says is
# missed; the loader's lines are shown until it asks for the image, then the image
# goes out and the rest is shown.
boot-serial: $(BUILD)/top.fs $(OS_IMG)
	$(PYTHON) boot_serial.py --port $(PORT) --bitstream $(BUILD)/top.fs \
		--image $(OS_IMG) --wait $(WAIT)

clean:
	rm -rf $(BUILD)

.PHONY: all boot test test-iodec board seeds flash burn os-burn os-send boot-serial fonts-sd clean
.PRECIOUS: $(BUILD)/%.json $(BUILD)/boot.o
