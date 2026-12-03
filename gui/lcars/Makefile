# LCARS, the GUI of the mp32's FORTH (rename to Makefile: mv Makefile.txt Makefile).
#   make                  build/lcars.blk: the source blocks of lcars.fb (from block
#                         10000), made by ../../forth/tools/blocks.py
#   make send PORT=COM4   build/lcars.blk, then the terminal: type 10000 RECEIVE on the
#                         board, then 10000 LOAD (it loads and starts the GUI)
#   make term PORT=COM4   only the terminal (FORTH already runs)
#   make clean
#
# FORTH must run on the board first (../../forth: make boot-serial, or the card boots
# it). The terminal is ../../computer/boot_serial.py (pyserial); in the MinGW shell
# start it through winpty so it gets every key at once: make send PYTHON="winpty python".

BUILD  ?= build
PYTHON ?= python
PORT   ?= COM4
FIRST  ?= 10000
FORTH   = ../../forth
COMP    = ../../computer

all: $(BUILD)/lcars.blk

$(BUILD)/lcars.blk: lcars.fb $(FORTH)/tools/blocks.py
	mkdir -p $(BUILD)
	$(PYTHON) $(FORTH)/tools/blocks.py --first $(FIRST) -o $@ lcars.fb

send: $(BUILD)/lcars.blk
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only --send $<

term:
	$(PYTHON) $(COMP)/boot_serial.py --port $(PORT) --terminal-only

clean:
	rm -rf $(BUILD)

.PHONY: all send term clean
