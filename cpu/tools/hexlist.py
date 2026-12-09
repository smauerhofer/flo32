#!/usr/bin/env python3
"""hexlist.py: the CODE bytes of an flo32as listing as a hex file, one byte a line from
address 0, padded with 00 to a size (the programs of the stage 2 test benches).

  flo32as -o build/irq.o -l build/irq.lst irq.s
  python3 ../tools/hexlist.py build/irq.lst irq.hex 2048 "the comment of line 1"
"""
import re
import sys

lst, out, size = sys.argv[1], sys.argv[2], int(sys.argv[3], 0)
note = sys.argv[4] if len(sys.argv) > 4 else ""
mem = [0] * size
line = re.compile(r'^CODE\s+:([0-9A-F]{8})\s+(?:\+\d+\s+)?((?:[0-9A-F]{2} )*[0-9A-F]{2})')
for l in open(lst, encoding="latin-1"):
    m = line.match(l)
    if m:
        a = int(m.group(1), 16)
        for k, b in enumerate(m.group(2).split()):
            if a + k >= size:
                sys.exit(f"hexlist: {lst}: byte at {a + k:#x} beyond {size:#x}")
            mem[a + k] = int(b, 16)
with open(out, "w") as f:
    if note:
        f.write(f"// {note}\n")
    f.writelines(f"{b:02X}\n" for b in mem)
print(f"{out}: {size} bytes")
