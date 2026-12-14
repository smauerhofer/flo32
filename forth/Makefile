# The FORTH kernel of the flo32 computer (rename to Makefile).
#   make            build/forth.img: the kernel as an image for the boot loader
#                   (and build/forth.lst, forth.map)
#   make test       the whole computer in simulation (forth_tb.v): it boots the kernel
#                   from the flash's model, and the test bench talks to it over the
#                   serial port and the keyboard (about half an hour)
#   make test-quick only the boot and the screen (a few minutes)
#   make test-edit  only the boot and the block editor EDIT
#   make heads      fill in the headers' links and lengths in forth.s (tools/heads.py;
#                   make checks them before every build)
#   make reference  reference.md: every word (tools/reference.py, from forth.s,
#                   wordlists.fs, asm.fs, editor.fs and source/file.fb)
#   make boot-serial PORT=COM4
#                   start the board again (the bitstream of ../computer, as there) and
#                   boot build/forth.img over the serial port, then a terminal: what
#                   you type goes to FORTH (Ctrl-] to stop); INSTALL there gets
#                   build/forth.img too (hold S2 to pass over the flash and the card)
#   make send PORT=COM4
#                   only send build/forth.img, to a loader that waits for it
#   make term PORT=COM4 [SEND=file]
#                   only the terminal (SEND: the file sent whenever the board asks
#                   for an image: the loader, RECEIVE, INSTALL)
#   make install PORT=COM4
#                   the terminal; type INSTALL: build/forth.img goes onto the card
#                   (the range BOOT), which then boots it
#   make blocks FB=demo.fb [FIRST=1024] PORT=COM4
#                   FORTH source written here (demo.fb, tools/blocks.py: @block and
#                   @shadow sections) as source blocks: build/demo.blk, then the
#                   terminal; type 1024 RECEIVE: the blocks go to 1024, 1025, ...
#   make system PORT=COM4
#                   the system's source blocks (source/file.fb: the vocabulary FILE,
#                   the directories) as build/file.blk, then the terminal; type
#                   512 RECEIVE: they go to the range SYSTEM, whose first block COLD
#                   loads at every start
#   make file FILE=song.mp3 PORT=COM4
#                   any file of the PC (build/song.mp3.img, an image of it), then the
#                   terminal; type 0 RECEIVE-FILE song.mp3 (or /music/song.mp3): it goes
#                   into DATA after the last file there, with an entry in the
#                   directory (its kind and format by the extension)
#   make fonts PORT=COM4
#                   the terminal; type 256 RECEIVE: ../computer/build/fonts.bin goes
#                   onto the card (the range FONTS)
#   make burn       write build/forth.img into the board's flash at $400000, where the
#                   boot loader looks first (the bitstream at 0 stays)
#   make clean
#
# The terminal is ../computer/boot_serial.py (pyserial: python -m pip install pyserial).
# In the MinGW shell (mintty) start it through winpty so it gets every key at once:
# make boot-serial PYTHON="winpty python". Without winpty it works a line at a time.
#
# The assembler, the linker and flo32img come from ../toolchain/bin; the computer's
# Verilog, the boot loader and the fonts from ../computer (make there first builds
# them: make -C ../computer boot).

BUILD   ?= build
TOOLS   ?= ../toolchain/bin
AS       = $(TOOLS)/flo32as
LD       = $(TOOLS)/flo32ld
IMG      = $(TOOLS)/flo32img
# the toolchain itself (its .dll: the same on Windows and Linux): when it is built
# again (an opcode changed, ...), everything assembled with it is built again too
TOOLDEP  = $(wildcard $(TOOLS)/flo32as.dll $(TOOLS)/flo32ld.dll $(TOOLS)/Flo32.Core.dll)
PYTHON  ?= python
PORT    ?= COM4
FIRST   ?= 1024
WAIT    ?= 30
COMP     = ../computer
OS_FLASH = 0x400000

CPU = ../cpu/cpu.v ../cpu/irqc.v ../cpu/perf.v \
      ../cpu/stage1/fetch.v ../cpu/stage1/pc.v ../cpu/stage1/irq_sequence.v \
      ../cpu/stage2/decode.v ../cpu/stage2/decoder.v ../cpu/stage2/regfile.v \
      ../cpu/stage2/sequencer.v \
      ../cpu/stage3/execute.v ../cpu/stage3/forward.v ../cpu/stage3/alu.v \
      ../cpu/stage3/mul.v ../cpu/stage3/flags.v ../cpu/stage3/cond.v \
      ../cpu/stage3/stackregs.v ../cpu/stage3/scratch.v ../cpu/stage3/tmplh.v \
      ../cpu/stage4/memaccess.v ../cpu/stage5/writeback.v
MEM = ../cpu/stage4/memsys.v ../cpu/stage4/membus.v ../cpu/stage4/bram.v \
      ../cache/cache.v ../cache/sdram.v
DEV = $(COMP)/iodec.v ../uart/uart.v ../uart/uart_rx.v ../uart/uart_tx.v ../uart/fifo.v \
      ../sdcard/sdcard.v ../audio/audio.v ../keyboard/keyboard.v ../timer/timer.v ../rtc/i2c.v \
      ../extint/extint.v \
      ../display/video.v ../display/sprites.v $(COMP)/raster.v $(COMP)/tmds.v \
      ../net/eth.v ../net/rmii_rx.v ../net/rmii_tx.v ../net/crc32.v
COMPUTER = $(COMP)/computer.v $(CPU) $(MEM) $(DEV)
MODELS   = ../cache/sdram_model.v $(COMP)/flash_model.v ../sdcard/sd_model.v \
           ../keyboard/ch9350.v

all: $(BUILD)/forth.img

# ---------------------------------------------------------------- the kernel
heads:
	$(PYTHON) tools/heads.py --fix forth.s

reference: forth.s wordlists.fs asm.fs editor.fs source/file.fb tools/reference.py
	$(PYTHON) tools/reference.py forth.s wordlists.fs asm.fs editor.fs source/file.fb reference.md

$(BUILD)/forth.o: forth.s memmap.inc wordlists.fs asm.fs editor.fs tools/heads.py $(TOOLDEP)
	mkdir -p $(BUILD)
	$(PYTHON) tools/heads.py forth.s
	$(AS) -o $@ -l $(BUILD)/forth.lst $<

$(BUILD)/forth.bin: $(BUILD)/forth.o forth.cfg $(TOOLDEP)
	$(LD) -C forth.cfg -o $@ -m $(BUILD)/forth.map $<

$(BUILD)/forth.img: $(BUILD)/forth.bin
	$(IMG) -o $@ $<
	$(IMG) --info $@

# ---------------------------------------------------------------- simulation
DATA = $(BUILD)/boot.hex $(BUILD)/startfonts.hex $(BUILD)/palette.hex

test: $(BUILD)/forth_tb.vvp $(DATA) $(BUILD)/forth.img
	cd $(BUILD) && vvp forth_tb.vvp

$(BUILD)/forth_tb.vvp: forth_tb.v $(COMPUTER) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s forth_tb -o $@ $^

test-quick: $(BUILD)/forth_quick.vvp $(DATA) $(BUILD)/forth.img
	cd $(BUILD) && vvp forth_quick.vvp

$(BUILD)/forth_quick.vvp: forth_tb.v $(COMPUTER) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -DSCREEN_ONLY -s forth_tb -o $@ $^

test-edit: $(BUILD)/forth_edit.vvp $(DATA) $(BUILD)/forth.img
	cd $(BUILD) && vvp forth_edit.vvp

$(BUILD)/forth_edit.vvp: forth_tb.v $(COMPUTER) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -DEDIT_ONLY -s forth_tb -o $@ $^

$(BUILD)/boot16.hex: $(COMP)/boot.s $(COMP)/boot.cfg $(TOOLDEP)
	mkdir -p $(BUILD)
	$(AS) -o $(BUILD)/boot.o -l $(BUILD)/boot.lst $(COMP)/boot.s
	$(LD) -C $(COMP)/boot.cfg -o $@ -m $(BUILD)/boot.map $(BUILD)/boot.o

# the block RAM is 8 bytes wide (../cpu/stage4/bram.v): each 16-byte line of the
# linker's file becomes two rows, its low half (the last 16 digits) first
SPLIT_HEX = awk '{ sub(/\r$$/, "") } length($$0) == 32 { print substr($$0, 17, 16); \
            print substr($$0, 1, 16); next } { print }'
$(BUILD)/boot.hex: $(BUILD)/boot16.hex
	$(SPLIT_HEX) $< > $@

$(BUILD)/%.hex: ../display/%.hex
	mkdir -p $(BUILD)
	cp $< $@

# ---------------------------------------------------------------- the board
boot-serial: $(BUILD)/forth.img
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --bitstream $(COMP)/build/top.fs \
		--image $(BUILD)/forth.img --wait $(WAIT) --terminal --send $(BUILD)/forth.img

send: $(BUILD)/forth.img
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --image $(BUILD)/forth.img --send-only

term:
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only $(if $(SEND),--send $(SEND))

file:
	@test -n "$(FILE)" || { echo "make file FILE=name PORT=COM4"; exit 1; }
	mkdir -p $(BUILD)
	$(IMG) -o $(BUILD)/$(notdir $(FILE)).img $(FILE)
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/$(notdir $(FILE)).img

install: $(BUILD)/forth.img
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/forth.img

BLK_OUT = $(BUILD)/$(notdir $(basename $(FB))).blk

blocks:
	@test -n "$(FB)" || { echo "make blocks FB=file.fb [FIRST=1024] PORT=COM4"; exit 1; }
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first $(FIRST) -o $(BLK_OUT) $(FB)
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BLK_OUT)

system:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 512 -o $(BUILD)/file.blk source/file.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/file.blk

fonts:
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(COMP)/build/fonts.bin

burn: $(BUILD)/forth.img
	openFPGALoader -b tangnano20k --external-flash -o $(OS_FLASH) --file-type bin $<

clean:
	rm -rf $(BUILD)

.PHONY: all heads reference test test-quick test-edit boot-serial send term install file system blocks fonts burn clean
.PRECIOUS: $(BUILD)/forth.o $(BUILD)/forth.bin
