# The SDRAM test on the Tang Nano 20K: which clock phase and RD_LAT work at 126 MHz?
#   make board      synthesize, place and route, pack: build/126_io1_neg0/top.fs
#   make flash      send it to the board (into its SRAM: gone after power-off, and then
#                   the board starts from its flash again, with flo32)
#   make term PORT=COM4
#                   show what the board says (Ctrl-] stops). S1 on the board starts the
#                   test over. Needs pyserial: python -m pip install pyserial
#   make clean      throw away what the build made
#
# For all of them:
#   IOREG=0         the controller's registers anywhere in the chip, as in flo32, not in
#                   the pins' I/O cells (the first test, 2026-12-19: one phase worked)
#   RD_NEG=1        the controller takes the data at the falling edge, half a tick earlier
#   MHZ=108, MHZ=84 a slower clock (126 if not given)
#   SEED=3          another seed of the placer: do the same phases still work?
# Each combination has its own folder in build/, so no make clean is needed between them.
#
# There is no make burn: the test is not meant to stay on the board.

MHZ    ?= 126
IOREG  ?= 1
RD_NEG ?= 0
SEED   ?=
PORT   ?= COM4
PYTHON ?= python
# the board must not be sending when it is loaded (../computer/boot_serial.py, hush)
HUSH   ?= $(PYTHON) ../computer/boot_serial.py --port $(PORT) --hush

BUILD   = build/$(MHZ)_io$(IOREG)_neg$(RD_NEG)$(if $(SEED),_seed$(SEED))
DEVICE  = GW2AR-LV18QN88C8/I7
FAMILY  = GW2A-18C
SRC     = top.v pll.v control.v tester.v report.v ../cache/sdram.v

all: board

board: $(BUILD)/top.fs

$(BUILD)/top.json: $(SRC)
	mkdir -p $(BUILD)
	yosys -q -l $(BUILD)/synth.log -p "read_verilog $(SRC); \
		chparam -set MHZ $(MHZ) -set IOREG $(IOREG) -set RD_NEG $(RD_NEG) top; \
		synth_gowin -top top -json $@"

$(BUILD)/top_pnr.json: $(BUILD)/top.json top.cst
	nextpnr-himbaechel --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=top.cst \
		--freq $(MHZ) --json $< --write $@ $(if $(SEED),--seed $(SEED)) \
		2>&1 | tee $(BUILD)/pnr.log | grep -E "Max frequency|ERROR|IOLOGIC"
	@! grep -q "^ERROR" $(BUILD)/pnr.log || \
		{ echo "too slow or not placed: try another seed (SEED=2)"; exit 1; }

$(BUILD)/top.fs: $(BUILD)/top_pnr.json
	gowin_pack -d $(FAMILY) -o $@ $<

flash: $(BUILD)/top.fs
	$(HUSH)
	openFPGALoader -b tangnano20k $<

term:
	$(PYTHON) -m serial.tools.miniterm $(PORT) 115200

clean:
	rm -rf build

.DELETE_ON_ERROR:
.PHONY: all board flash term clean
.PRECIOUS: $(BUILD)/top.json $(BUILD)/top_pnr.json
