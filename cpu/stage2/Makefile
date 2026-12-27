# Stage 2 of the flo32 processor: decode.
#   make test             run the test benches
#   make test-decode      run one of them: regfile, sequencer, decode (the whole
#                         pipeline, fetch to writeback, on random machine code) or
#                         lisp (the LISP opcodes in a real program, lisp.s) or
#                         loop (the counted loops UNEXT, NEXT2, NEXT3 in a real
#                         program, loop.s) or lith (LITH and LIT of 32 bits in a
#                         real program, lith.s) or irq (interrupts and exceptions
#                         through the whole processor, cpu.v, in a real program,
#                         irq.s) or minmax (ABS, MIN .. MAXU, two steps since
#                         2026-12-12, in a program: minmax.s, assembled by hand)
#   make trace-decode     decode with -DTRACE: writes build/decode_trace.txt (every
#                         register write, store and jump, tick by tick), to compare
#                         two versions of the decoder
#   make size             what decode takes on the chip
#   make clean            throw away what the build made
BUILD ?= build

# The building blocks of this stage. Test benches pick what they need.
# wildcard keeps only the files that are already there, so you can build as you go.
BLOCKS = $(wildcard regfile.v sequencer.v decoder.v decode.v)

# The sequencer is tested with the real fetch stage, decode with the whole pipeline.
OTHERS = ../cpu.v ../irqc.v ../stage1/fetch.v ../stage1/pc.v ../stage1/irq_sequence.v \
         ../stage3/execute.v ../stage3/forward.v ../stage3/alu.v ../stage3/mul.v \
         ../stage3/flags.v ../stage3/cond.v ../stage3/stackregs.v \
         ../stage3/scratch.v ../stage3/tmplh.v ../stage3/stackcache.v \
         ../stage4/memaccess.v ../stage5/writeback.v

test: test-regfile test-sequencer test-decode test-lisp test-loop test-lith test-irq test-minmax

# Simulation: iverilog compiles a test bench, vvp runs it. FLO32_SIM: mul.v uses its
# simulation model instead of the chip's multiplier.
$(BUILD)/%_tb.vvp: %_tb.v $(BLOCKS) $(OTHERS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -s $*_tb -o $@ $^

test-%: $(BUILD)/%_tb.vvp
	cd $(BUILD) && vvp $*_tb.vvp

# The same test bench with the trace on: compare build/decode_trace.txt before and
# after a change that must not change what the processor does.
$(BUILD)/decode_trace_tb.vvp: decode_tb.v $(BLOCKS) $(OTHERS)
	mkdir -p $(BUILD)
	iverilog -g2005 -DFLO32_SIM -DTRACE -s decode_tb -o $@ $^

trace-decode: $(BUILD)/decode_trace_tb.vvp
	cd $(BUILD) && vvp decode_trace_tb.vvp

size: decode.v decoder.v regfile.v sequencer.v
	yosys -p "read_verilog $^; synth_gowin -top decode -nowidelut; stat"

clean:
	rm -rf $(BUILD)

.PHONY: test trace-decode size clean
.PRECIOUS: $(BUILD)/%_tb.vvp
