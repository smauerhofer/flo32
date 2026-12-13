#!/usr/bin/env python3
"""best_seed.py: picks the best of several nextpnr runs (make seeds, Makefile).

    python best_seed.py BUILD SEED [SEED ...]

Each run is in BUILD/seed_N/ (pnr.log, top_pnr.json). The routed result is the last
"Max frequency for clock 'clocks.cpu_clk'" line of a log (the first one is only the
estimate after placement). The run with the highest routed cpu_clk that routed at all
is copied to BUILD/top_pnr.json and BUILD/pnr.log, so make flash and the rest take it.
Prints every seed's result. Exit code 1 if no seed routed.
"""
import os
import re
import shutil
import sys

CLOCKS = ("clocks.cpu_clk", "blue_serializer.pixel_clk", "flo32.eth_ref_clk")


def routed(log_path):
    """The last (routed) Max frequency of each clock, or None if the run failed."""
    try:
        text = open(log_path, encoding="utf-8", errors="replace").read()
    except OSError:
        return None
    if "ERROR" in text or "Program finished normally" not in text:
        return None
    freq = {}
    for m in re.finditer(r"Max frequency for clock\s+'([^']+)':\s+([0-9.]+) MHz \((PASS|FAIL)", text):
        freq[m.group(1)] = (float(m.group(2)), m.group(3))
    return freq if "clocks.cpu_clk" in freq else None


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    build, seeds = sys.argv[1], sys.argv[2:]
    best = None
    print("seed   cpu_clk     pixel_clk   eth_ref_clk")
    for s in seeds:
        d = os.path.join(build, "seed_" + s)
        f = routed(os.path.join(d, "pnr.log"))
        if f is None:
            print("%-6s failed (see %s)" % (s, os.path.join(d, "pnr.log")))
            continue
        cols = ["%7.2f %s" % (f[c][0], f[c][1]) if c in f else "      -     " for c in CLOCKS]
        print("%-6s %s" % (s, "  ".join(cols)))
        if f["clocks.cpu_clk"][1] == "PASS" and all(f[c][1] == "PASS" for c in f):
            if best is None or f["clocks.cpu_clk"][0] > best[1]:
                best = (s, f["clocks.cpu_clk"][0])
    if best is None:
        print("no seed routed with every clock passing")
        return 1
    d = os.path.join(build, "seed_" + best[0])
    shutil.copyfile(os.path.join(d, "top_pnr.json"), os.path.join(build, "top_pnr.json"))
    shutil.copyfile(os.path.join(d, "pnr.log"), os.path.join(build, "pnr.log"))
    print("best: seed %s, cpu_clk %.2f MHz -> %s/top_pnr.json, %s/pnr.log"
          % (best[0], best[1], build, build))
    return 0


if __name__ == "__main__":
    sys.exit(main())
