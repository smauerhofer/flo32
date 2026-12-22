# The video unit, with its screen in the SDRAM: test it, and see what the chip makes
# of it.
#   make test          run the test benches: the picture at 100 MHz (writes
#                      mixed.bmp, text.bmp, graphics.bmp, shape.bmp, layers.bmp and
#                      scrolled.bmp
#                      into build/), then the interrupts
#   make test-irq      only the interrupts (video_irq_tb.v: the line and the frame
#                      interrupt)
#   make test-clocks   run it at 42 (the processor's clock), 54 and 100 MHz
#   make size          synthesize the video unit alone (with its sprites, sprites.v)
#                      and count what it takes
#   make data          make palette.hex, fonts.hex, startfonts.hex, text.hex and
#                      pixels.hex again
#
# The fonts: startfonts.hex is what the computer starts with (font 0 Latin-1, 1 PETSCII,
# 2 PETSCII's text set, 3 the book's font.hex, 4 LCARS; tools/make_startfonts.py, the
# Latin-1 signs from font8x8_ext_latin.h, the LCARS font from tools/lcars_font.py). fonts.hex (normal, bold, italic, underlined
# from font.hex, tools/make_fonts.py) is kept for this test bench and for the SD card
# (../computer: make fonts-sd), from where FORTH can load them.
#   make clean
#
# The test bench needs the cache, the SDRAM controller and the SDRAM model from
# ../cache.

BUILD ?= build
CACHE  = ../cache

BLOCKS = video.v sprites.v $(CACHE)/cache.v $(CACHE)/sdram.v
MODELS = $(CACHE)/sdram_model.v
DATA   = $(BUILD)/fonts.hex $(BUILD)/palette.hex $(BUILD)/text.hex $(BUILD)/pixels.hex

test: test-video test-irq

$(BUILD)/video_irq_tb.vvp: video_irq_tb.v video.v sprites.v
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s video_irq_tb -o $@ $^

test-irq: $(BUILD)/video_irq_tb.vvp
	cd $(BUILD) && vvp video_irq_tb.vvp

$(BUILD)/%.hex: %.hex
	mkdir -p $(BUILD)
	cp $< $@

$(BUILD)/video_tb.vvp: video_tb.v $(BLOCKS) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s video_tb -o $@ $^

test-video: $(BUILD)/video_tb.vvp $(DATA)
	cd $(BUILD) && vvp video_tb.vvp

CLOCKS = 42 54 100

$(BUILD)/video_tb_%mhz.vvp: video_tb.v $(BLOCKS) $(MODELS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s video_tb -Pvideo_tb.CLK_MHZ=$* -o $@ $^

test-clocks: $(foreach f,$(CLOCKS),$(BUILD)/video_tb_$(f)mhz.vvp) $(DATA)
	cd $(BUILD) && for f in $(CLOCKS); do echo "--- $$f MHz"; vvp video_tb_$${f}mhz.vvp; done

# the colors, here and in the boot loader (palette0 in ../computer/boot.s)
palette.hex: tools/make_palette.py
	python3 tools/make_palette.py $@ ../computer/boot.s

fonts.hex: font.hex tools/make_fonts.py
	python3 tools/make_fonts.py font.hex $@

startfonts.hex: font.hex font8x8_ext_latin.h tools/make_startfonts.py tools/lcars_font.py
	python3 tools/make_startfonts.py font.hex font8x8_ext_latin.h $@

text.hex pixels.hex: tools/make_demo.py
	python3 tools/make_demo.py text.hex pixels.hex

data: palette.hex fonts.hex startfonts.hex text.hex pixels.hex

size: video.v sprites.v
	yosys -p "read_verilog $^; synth_gowin -top video; stat"

clean:
	rm -rf $(BUILD)

.PHONY: test test-video test-clocks size data clean
.PRECIOUS: $(BUILD)/video_tb.vvp $(BUILD)/video_tb_%mhz.vvp
