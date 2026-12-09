# The four interrupt inputs of the flo32 computer (on LED0 .. LED3's pins), as an I/O
# device: test it, and see what the chip makes of it.
#   make test          run the test bench (extint_tb.v)
#   make size          synthesize it alone and count what it takes
#   make clean         throw away what the build made
#
# There is no circuit for the board here: the inputs go there inside the computer,
# behind the I/O decoder (0xFFFF_0A00), on lines 7, 9, 11 and 13 of the interrupt
# controller.

BUILD ?= build

# The building blocks. Test benches pick what they need.
BLOCKS = extint.v

test: test-extint

# Simulation: iverilog compiles a test bench, vvp runs it.
$(BUILD)/%_tb.vvp: %_tb.v $(BLOCKS)
	mkdir -p $(BUILD)
	iverilog -g2005 -s $*_tb -o $@ $^

test-%: $(BUILD)/%_tb.vvp
	cd $(BUILD) && vvp $*_tb.vvp

# What the chip makes of it, as if its ports were pins.
size: $(BLOCKS)
	yosys -p "read_verilog $^; synth_gowin -top extint; stat"

clean:
	rm -rf $(BUILD)

.PHONY: test size clean
.PRECIOUS: $(BUILD)/%_tb.vvp
