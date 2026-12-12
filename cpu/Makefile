# The flo32 processor: one folder for each stage of the pipeline, each with its own
# Makefile. This one runs them all.
#   make test           run the test benches of every stage, and perf_tb
#   make test-stage1    run those of one stage
#   make test-perf      only perf_tb.v (the performance counters, perf.v)
#   make clean          throw away what the builds made
STAGES = $(sort $(wildcard stage*))

test: test-perf $(addprefix test-,$(STAGES))

# the performance counters (perf.v): not a stage, so here
build/perf_tb.vvp: perf_tb.v perf.v
	mkdir -p build
	iverilog -g2005 -o $@ $^

test-perf: build/perf_tb.vvp
	cd build && vvp perf_tb.vvp

test-%:
	$(MAKE) -C $* test

clean-%:
	$(MAKE) -C $* clean

clean: $(addprefix clean-,$(STAGES))
	rm -rf build

.PHONY: test test-perf clean
