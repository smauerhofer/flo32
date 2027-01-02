#!/usr/bin/env python3
"""deepdata.py: Messier's 110 objects for SKYVIEW, as a source block.

  python tools/deepdata.py DIR [../gui/lcars/skyview.fb]

DIR has messier.json of d3-celestial (https://github.com/ofrohn/d3-celestial, the directory
data). The block "SKYVIEW: Messier's objects" of the .fb file is written anew. Only needed
to change what is in it.

An object is two cells: its right ascension in 2^-23 turns (bits 31 .. 9), how wide it is in
arc minutes (8 .. 0); its declination in 2^-21 turns (31 .. 12), its kind (11 .. 8, KINDS),
10 times its magnitude (6 .. 0).
"""
import json
import math
import os
import re
import sys

TITLE = '@block title="SKYVIEW: Messier\'s objects" type=part\n'
KINDS = "oc gc s e i sfr rn pn snr pos".split()
NAMES = {31: "Andromeda Galaxy", 33: "Triangulum Galaxy", 51: "Whirlpool Galaxy", 101: "Pinwheel Galaxy",
         104: "Sombrero Galaxy", 102: "Spindle Galaxy", 73: "Four stars", 40: "Double star",
         24: "Star cloud", 76: "Little Dumbbell"}


def main():
    where = sys.argv[1]
    fb = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "gui", "lcars", "skyview.fb")
    found = {}
    for x in json.load(open(os.path.join(where, "messier.json"), encoding="utf-8"))["features"]:
        p = x["properties"]
        ra, dec = x["geometry"]["coordinates"]
        wide = max([math.ceil(float(v)) for v in re.findall(r"[\d.]+", p["dim"])] or [0])
        found[int(p["name"][1:])] = (
            "$%08X ," % (round(ra / 360 * (1 << 23)) % (1 << 23) << 9 | wide),
            "$%08X ," % ((round(dec / 360 * (1 << 21)) & 0xFFFFF) << 12 | KINDS.index(p["type"]) << 8
                         | round(float(p["mag"]) * 10)),
            NAMES.get(int(p["name"][1:])) or re.sub("[^ -~]", "'", p["alt"]))
    assert sorted(found) == list(range(1, 111)), len(found)
    cells = [c for m in range(1, 111) for c in found[m][:2]]
    out = ["110 CONSTANT #DEEP   CREATE DEEP"]
    out += [" ".join(cells[i:i + 6]) for i in range(0, len(cells), 6)]
    out.append("CREATE DEEP-NAMES")
    row = ""
    for m in range(1, 111):
        name = found[m][2] + "|"
        if len(row + name) > 62:
            out.append('T," %s"' % row)
            row = ""
        row += name
    out += ['T," %s"' % row, "ALIGN"]
    text = open(fb, encoding="latin-1", newline="").read().replace("\r\n", "\n")
    at = text.index(TITLE)
    end = text.index("\n@block", at) + 1
    shadow = text[at:end].partition("@shadow\n")
    text = text[:at] + TITLE + "\n".join(out) + "\n" + "".join(shadow[1:]) + text[end:]
    open(fb, "w", encoding="latin-1", newline="\n").write(text)
    print("110 objects, %d lines" % len(out))


main()
