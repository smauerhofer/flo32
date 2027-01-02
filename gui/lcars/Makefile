# LCARS, the GUI of the flo32's FORTH, LEDIT, its block editor, TEDIT, its text editor,
# the MP3 player, and SKYVIEW, the astronomy viewer.
#   make                        build/lcars.blk (blocks 10000 ..) and build/ledit.blk
#                               (blocks 11000 ..) and build/tedit.blk (12000 ..), build/player.blk (13000 ..),
#                               build/skyview.blk (19000 ..), made by ../../forth/tools/blocks.py
#   make send PORT=COM4         build/lcars.blk, then the terminal: type 10000 RECEIVE on
#                               the board, then 10000 LOAD (it loads LEDIT and TEDIT too, starts the GUI)
#   make send-ledit PORT=COM4   build/ledit.blk, then the terminal: type 11000 RECEIVE,
#                               then 11000 LOAD (loads LCARS too when needed, edits SCR)
#   make send-tedit PORT=COM4   build/tedit.blk (blocks 12000 ..), then the terminal: type
#                               12000 RECEIVE, then 12000 LOAD (TEDIT, the text editor)
#   make send-player PORT=COM4  build/player.blk (blocks 13000 ..), then the terminal: type
#                               13000 RECEIVE (LCARS loads it when MUSIC is chosen; it needs
#                               the decoder: make mp3 in ../../forth)
#   make send-skyview PORT=COM4 build/skyview.blk (blocks 19000 ..), then the terminal: type
#                               19000 RECEIVE (LCARS loads it when ASTRO is chosen; it needs
#                               the time for astronomy: make fixed, make astro in ../../forth)
#   make update PORT=COM4       all five onto the card, only the blocks that changed, nothing
#                               to type on the board (../../forth/tools/update.py)
#   make term PORT=COM4         only the terminal (FORTH already runs)
#   make clean
#
# FORTH must run on the board first (../../forth: make boot-serial, or the card boots
# it). The terminal is ../../computer/boot_serial.py (pyserial); in the MinGW shell
# start it through winpty so it gets every key at once: make send PYTHON="winpty python".

BUILD  ?= build
PYTHON ?= python
PORT   ?= COM4
FIRST  ?= 10000
LEDIT  ?= 11000
TEDIT  ?= 12000
PLAYER ?= 13000
SKYVIEW ?= 19000
FORTH   = ../../forth
COMP    = ../../computer

all: $(BUILD)/lcars.blk $(BUILD)/ledit.blk $(BUILD)/tedit.blk $(BUILD)/player.blk $(BUILD)/skyview.blk

$(BUILD)/lcars.blk: lcars.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(FIRST) -o $@ lcars.fb

$(BUILD)/ledit.blk: ledit.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(LEDIT) -o $@ ledit.fb

$(BUILD)/tedit.blk: tedit.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(TEDIT) -o $@ tedit.fb

$(BUILD)/player.blk: player.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(PLAYER) -o $@ player.fb

$(BUILD)/skyview.blk: skyview.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(SKYVIEW) -o $@ skyview.fb

ledit: $(BUILD)/ledit.blk

tedit: $(BUILD)/tedit.blk

player: $(BUILD)/player.blk

skyview: $(BUILD)/skyview.blk

send: $(BUILD)/lcars.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

send-ledit: $(BUILD)/ledit.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

send-tedit: $(BUILD)/tedit.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

send-player: $(BUILD)/player.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

send-skyview: $(BUILD)/skyview.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

update:
	$(PYTHON) $(FORTH)/tools/update.py --port $(PORT) lcars.fb:$(FIRST) \
		ledit.fb:$(LEDIT) tedit.fb:$(TEDIT) player.fb:$(PLAYER) \
		skyview.fb:$(SKYVIEW)

term:
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only

clean:
	rm -rf $(BUILD)

.PHONY: all ledit tedit player skyview send send-ledit send-tedit send-player send-skyview update term clean
