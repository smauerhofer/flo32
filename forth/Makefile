# The FORTH kernel of the flo32 computer (rename to Makefile).
#   make            build/forth.img: the kernel as an image for the boot loader
#                   (and build/forth.lst, forth.map)
#   make test       the whole computer in simulation (forth_tb.v): it boots the kernel
#                   from the flash's model, and the test bench talks to it over the
#                   serial port and the keyboard (about half an hour)
#   make test-quick only the boot and the screen (hours: the kernel compiles
#                   its editor at the start, and 10 ms take over a minute)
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
#   make fetch PORT=COM4 [LIST=1] [FORCE=1] [FB=source/my.fb FIRST=4800]
#                   the other way: blocks edited on the board (LEDIT, EDIT) back into
#                   their .fb and .scm files (tools/fetch.py), all of CARD below, or
#                   the one file FB at FIRST; an FB that does not exist is made.
#                   LIST=1 only says what differs. A file that is not committed, or
#                   newer than the board's, stays as it is (FORCE=1: not). FORTH shows
#                   its prompt, no terminal open; nothing to type on the board
#   make update PORT=COM4 [LIST=1] [FORCE=1] [FB=source/demo.fb FIRST=1024]
#                   the .fb and .scm files (all of CARD below, or FB at FIRST) onto the
#                   card: only the blocks that differ, fast, each read back and checked
#                   (tools/update.py). Nothing to type on the board: no RECEIVE; its
#                   prompt, no terminal open. A file with blocks edited on the board is
#                   not sent: make fetch first (FORCE=1: sent, they are overwritten).
#                   LIST=1 only says what differs
#   make mp3 PORT=COM4
#                   the MP3 decoder (source/mp3.fb) as build/mp3.blk, then the
#                   terminal; type 5200 RECEIVE. PLAY and LCARS load it when needed
#   make words PORT=COM4
#                   what every word does (source/words.fb, which make reference
#                   writes) as build/words.blk, then the terminal; type 5400 RECEIVE.
#                   LEDIT's Ctrl-W shows it. Again after words were added
#   make png PORT=COM4
#                   the PNG decoder (source/png.fb) as build/png.blk, then the
#                   terminal; type 5350 RECEIVE. SHOW and LCARS load it when needed
#   make jpeg PORT=COM4
#                   the JPEG decoder (source/jpeg.fb) as build/jpeg.blk, then the
#                   terminal; type 5370 RECEIVE. SHOW and LCARS load it when needed
#   make jpegp PORT=COM4
#                   its part for progressive JPEGs (source/jpegp.fb) as
#                   build/jpegp.blk; type 5600 RECEIVE. JPEG-SHOW loads it
#   make mp3gen     writes the blocks "MP3: DCT", "MP3: IMDCT ..." of source/mp3.fb
#                   anew (tools/mp3gen.py), after checking them
#   make fft PORT=COM4
#                   the FFT (source/fft.fb) as build/fft.blk, then the terminal; type
#                   5300 RECEIVE. LCARS's player loads it when needed
#   make fixed PORT=COM4
#                   64-bit fixed-point numbers (source/fixed.fb) as build/fixed.blk,
#                   then the terminal; type 4900 RECEIVE. astro.fb loads it when needed
#   make astro PORT=COM4
#                   calendar and time for astronomy (source/astro.fb) as
#                   build/astro.blk, then the terminal; type 4950 RECEIVE, 4950 LOAD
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
#   make put FILE=song.mp3 [TO=music/album] PORT=COM4
#                   a file, or a directory with all in it, of any size, fast (2,625,000
#                   baud, about 210 KB a second) into the directory TO of the card, made
#                   when it is not there; each file read back and checked. Nothing to
#                   type on the board, no terminal open; FILE with spaces in quotes
#                   (tools/put.py, which takes several at once)
#   make get FILE=music/song.mp3 TO=C:/some/directory [FORCE=1] PORT=COM4
#                   the other way: a file of the card, or a directory with all in it (.
#                   all of the card), into the directory TO of the PC, 73 KB a
#                   second (tools/get.py). A file there with other contents stays (FORCE=1: it is
#                   replaced). make get LIST=1 [FILE=music] only shows what is there
#   make backup ZIP=C:/some/flo32.zip [MUSIC=1] [UPTO=32768] [FORCE=1] PORT=COM4
#                   the card, which stays in the board, into a ZIP file as flo32card's:
#                   the volume block, the kernel, the fonts, the programs up to block UPTO, the list of
#                   the files, and what is in them but for the music (MUSIC=1: that too,
#                   which takes hours); read twice and compared (tools/backup.py)
#   make card PORT=COM4 [VOLUME=flo32] [BURN=0] [SLIDES=0]
#                   a new board and a new SD card in one go, nothing to type on the
#                   board (tools/card.py): the bitstream into the flash (BURN=0: not),
#                   then over the serial port the kernel, S" flo32" NEW-VOLUME,
#                   INSTALL (the kernel onto the card, never into the flash), the
#                   fonts, the system blocks, every app of source/ and the GUI
#                   (../gui/lcars: LCARS 10000, LEDIT 11000, TEDIT 12000, the MP3
#                   player 13000, the astronomy viewer 19000) at its block
#                   (CARD below), with the two slideshows' fonts and pictures
#                   (SLIDES=0: not; they need Pillow and the pictures the web); then
#                   it starts the board again, checks that it boots from the card and
#                   makes the directories games and apps (DIRS below).
#                   About 5 minutes. The same brings an older board up to date (a
#                   kernel at $400000 made void; an older kernel on the card installs
#                   the new one, then the board starts again). An app the
#                   card starts (a startup block) is ended with ESC and the startup
#                   block removed; if ESC does not end it, hold S2 until the prompt.
#                   NEW-VOLUME rewrites block 0 (the ranges, no startup block)
#   make dirs PORT=COM4
#                   only the directories games and apps (DIRS below), on a card in use:
#                   entries for the apps that are on it; what is there already stays
#   make fonts PORT=COM4
#                   the terminal; type 256 RECEIVE: ../computer/build/fonts.bin goes
#                   onto the card (the range FONTS)
#   make test-files the file system (source/file.fb) tested on the PC, on a card that is
#                   only in its memory (tools/filetest.py): damaged and unreadable blocks,
#                   refused writes, the power off and Ctrl-C at any moment. No board
#   make test-time  the fixed-point numbers and the time for astronomy (source/fixed.fb,
#                   source/astro.fb) tested on the PC (tools/timetest.py), against published values. No board
#   make test-sky   what the astronomy viewer (../gui/lcars/skyview.fb) reckons, tested on
#                   the PC (tools/skytest.py), against JPL's positions. No board
#   make iss PORT=COM4  the orbits of the ISS and Tiangong as they are now: fetched from
#                   CelesTrak and written to block 19190 of the card (tools/issdata.py)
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
HUSH    ?= $(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --hush
OS_FLASH = 0x400000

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
DEV = $(COMP)/iodec.v ../uart/uart.v ../uart/uart_rx.v ../uart/uart_tx.v ../uart/fifo.v \
      ../sdcard/sdcard.v ../audio/audio.v ../keyboard/keyboard.v ../timer/timer.v ../rtc/i2c.v \
      ../extint/extint.v \
      ../display/video.v ../display/sprites.v ../display/blitter.v $(COMP)/raster.v $(COMP)/tmds.v $(COMP)/hdmi.v \
      ../net/eth.v ../net/rmii_rx.v ../net/rmii_tx.v ../net/crc32.v
COMPUTER = $(COMP)/computer.v $(CPU) $(MEM) $(DEV)
MODELS   = ../cache/sdram_model.v $(COMP)/flash_model.v ../sdcard/sd_model.v \
           ../keyboard/ch9350.v

all: $(BUILD)/forth.img

# ---------------------------------------------------------------- the kernel
heads:
	$(PYTHON) tools/heads.py --fix forth.s

reference: forth.s wordlists.fs asm.fs editor.fs source/file.fb lisp.md tools/reference.py
	$(PYTHON) tools/reference.py forth.s wordlists.fs asm.fs editor.fs source/file.fb lisp.md reference.md source/words.fb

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

put:
	@test -n "$(FILE)" || { echo "make put FILE=name [TO=directory] PORT=COM4"; exit 1; }
	$(PYTHON) tools/put.py --port $(PORT) $(if $(TO),--to "$(TO)") "$(FILE)"

get:
	@test -n "$(LIST)" || test -n "$(FILE)" -a -n "$(TO)" || { echo "make get FILE=name TO=directory PORT=COM4, or make get LIST=1"; exit 1; }
	$(PYTHON) tools/get.py --port $(PORT) $(if $(LIST),--list,--to "$(TO)") $(if $(FORCE),--force) $(if $(FILE),"$(FILE)")

backup:
	@test -n "$(ZIP)" || { echo "make backup ZIP=C:/some/flo32.zip PORT=COM4"; exit 1; }
	$(PYTHON) tools/backup.py --port $(PORT) $(if $(MUSIC),--music) $(if $(UPTO),--upto $(UPTO)) $(if $(FORCE),--force) "$(ZIP)"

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

mp3:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5200 -o $(BUILD)/mp3.blk source/mp3.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/mp3.blk

fft:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5300 -o $(BUILD)/fft.blk source/fft.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/fft.blk

fixed:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 4900 -o $(BUILD)/fixed.blk source/fixed.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/fixed.blk

astro:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 4950 -o $(BUILD)/astro.blk source/astro.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/astro.blk

png:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5350 -o $(BUILD)/png.blk source/png.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/png.blk

jpeg:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5370 -o $(BUILD)/jpeg.blk source/jpeg.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/jpeg.blk

jpegp:
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5600 -o $(BUILD)/jpegp.blk source/jpegp.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/jpegp.blk

words: reference
	mkdir -p $(BUILD)
	$(PYTHON) tools/blocks.py --first 5400 -o $(BUILD)/words.blk source/words.fb
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(BUILD)/words.blk

mp3gen:
	$(PYTHON) tools/mp3gen.py source/mp3.fb

fonts:
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $(COMP)/build/fonts.bin

# ---------------------------------------------------------------- a new card
# FILE:BLOCK, in this order: each goes to the card with BLOCK RECEIVE (.fb / .scm as
# source blocks, tools/blocks.py --first BLOCK; the rest as they are)
VOLUME  ?= flo32
BURN    ?= 1
SLIDES  ?= 1
CARD     = $(COMP)/build/fonts.bin:256 source/file.fb:512 \
           source/demo.fb:1024 source/invaders.fb:1100 source/climb.fb:1200 \
           source/chess.fb:1300 source/firefly.fb:1400 source/lander.fb:1500 \
           source/brickfall.fb:1600 source/defense.fb:1700 source/swarm.fb:1800 \
           source/pwm.fb:1900 source/patrol.fb:2000 source/fixed.fb:4900 source/astro.fb:4950 source/scheme.fb:5000 \
           source/mp3.fb:5200 source/fft.fb:5300 source/inflate.fb:5310 source/zip.fb:5330 source/png.fb:5350 source/jpeg.fb:5370 source/words.fb:5400 source/jpegp.fb:5600 source/hello.scm:6000 \
           ../gui/lcars/lcars.fb:10000 ../gui/lcars/ledit.fb:11000 ../gui/lcars/tedit.fb:12000 \
           ../gui/lcars/player.fb:13000 ../gui/lcars/skyview.fb:19000 \
           source/entris.fb:20000 source/grenchen.fb:21000
SLIDES_DATA = $(BUILD)/entris.fnt:20100 $(BUILD)/grenchen.fnt:21100 \
              $(BUILD)/grenchen.pic:21200
# the directories make card and make dirs make: NAME=BLOCK,... the apps at these blocks
# (of CARD), named by their titles or as given after the block
DIRS     = --dir games=1100,1200,1300,1400,1500,1600,1700,1800,2000 \
           --dir apps=1024,5000,1900:PWM,20000,21000
CARD_ALL = $(CARD) $(if $(filter 0,$(SLIDES)),,$(SLIDES_DATA))

card: $(BUILD)/forth.img $(if $(filter 0,$(SLIDES)),,$(BUILD)/entris.fnt $(BUILD)/grenchen.fnt $(BUILD)/grenchen.pic)
	$(MAKE) -C $(COMP) board fonts-sd
	$(PYTHON) tools/card.py --port $(PORT) --bitstream $(COMP)/build/top.fs \
		--kernel $(BUILD)/forth.img --volume $(VOLUME) --build $(BUILD)/card \
		$(if $(filter 0,$(BURN)),--no-burn) $(DIRS) $(CARD_ALL)

test-files:
	$(PYTHON) tools/filetest.py

test-time:
	$(PYTHON) tools/timetest.py

test-sky:
	$(PYTHON) tools/skytest.py

# the orbits of the ISS and Tiangong, as they are now, for the astronomy viewer (block 19190)
iss:
	mkdir -p $(BUILD)
	$(PYTHON) tools/issdata.py $(BUILD)/iss.fb
	$(PYTHON) tools/update.py --port $(PORT) $(BUILD)/iss.fb:19190

fetch:
	$(PYTHON) tools/fetch.py --port $(PORT) $(if $(LIST),--list) $(if $(FORCE),--force) \
		$(if $(FB),$(FB):$(FIRST),$(CARD))

update:
	$(PYTHON) tools/update.py --port $(PORT) $(if $(LIST),--list) $(if $(FORCE),--force) \
		$(if $(FB),$(FB):$(FIRST),$(CARD))

dirs:
	$(PYTHON) tools/card.py --port $(PORT) --build $(BUILD)/card --dirs-only $(DIRS) $(CARD)

# the slideshows' smooth fonts and pictures (Pillow; the pictures fetched once into
# build/grenchen/)
$(BUILD)/entris.fnt: source/entris.fb tools/entris_font.py
	mkdir -p $(BUILD)
	$(PYTHON) tools/entris_font.py source/entris.fb $@

$(BUILD)/grenchen.fnt: source/grenchen.fb tools/entris_font.py
	mkdir -p $(BUILD)
	$(PYTHON) tools/entris_font.py --block 21100 source/grenchen.fb $@

$(BUILD)/grenchen.pic: tools/grenchen_pics.py
	mkdir -p $(BUILD)
	$(PYTHON) tools/grenchen_pics.py $@

burn: $(BUILD)/forth.img
	$(HUSH)
	openFPGALoader -b tangnano20k --external-flash -o $(OS_FLASH) --file-type bin $<

clean:
	rm -rf $(BUILD)

.PHONY: all heads reference test test-quick test-edit test-files test-time test-sky iss backup boot-serial send term install card dirs fetch update file put get system mp3 fft fixed astro png jpeg jpegp words mp3gen blocks fonts burn clean
.PRECIOUS: $(BUILD)/forth.o $(BUILD)/forth.bin
