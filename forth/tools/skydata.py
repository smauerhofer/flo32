#!/usr/bin/env python3
"""skydata.py: the stars and the constellations of SKYVIEW, as source blocks.

  python tools/skydata.py DIR [../gui/lcars/skyview.fb]

DIR has stars.6.json, starnames.json, constellations.json and constellations.lines.json of
d3-celestial (https://github.com/ofrohn/d3-celestial, the directory data). The blocks
whose titles begin with "SKYVIEW: data" are written anew in the .fb file, all together at
the place of the first one. Only needed to change what is in them.

A star is two cells: its right ascension in 2^-23 turns (bits 31 .. 9), its constellation
(8 .. 2), its colour (1, 0); its declination in 2^-21 turns (31 .. 12), its magnitude
(11 .. 5: 10 mag + 15), its Greek letter (4 .. 0; 0 none). The brightest comes first.
"""
import json
import os
import re
import sys

LIMIT, NAMED = 4.5, 3.1                 # magnitudes: in the table, with a name
TITLE = "SKYVIEW: data"
GREEK = ("Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron "
         "Pi Rho Sigma Tau Upsilon Phi Chi Psi Omega").split()
LETTERS = "αβγδεζηθικλμνξοπρστυφχψω"
MIRA = {"id": 10826, "properties": {"mag": 6.5, "bv": "1.0"},     # it is not in stars.6
        "geometry": {"coordinates": [34.8366, -2.9776]}}

LOST = {57439: "Cen", 78727: "Sco", 47193: "Dra", 36795: "Pup", 15549: "Ari", 109754: "Lac",
        33694: "Cam", 29997: "Cam", 13949: "Per"}       # without a constellation in starnames


def cells(ra, dec, low9, low12):
    a = round(ra / 360 * (1 << 23)) % (1 << 23) << 9 | low9
    d = (round(dec / 360 * (1 << 21)) & 0xFFFFF) << 12 | low12
    return ["$%08X ," % a, "$%08X ," % d]


def rows(items, n):
    return [" ".join(items[i:i + n]) for i in range(0, len(items), n)]


def texts(words):
    """Lines of T," ... " with the words, a | behind each."""
    out, line = [], ""
    for w in words:
        w = " ".join(w.split()) + "|"    # (thin spaces, too)
        if len(line) + len(w) > 64:
            out.append(line)
            line = ""
        line += w
    return ['T," %s"' % x for x in out + [line]]


def main():
    where = sys.argv[1]
    fb = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "gui", "lcars", "skyview.fb")
    load = lambda n: json.load(open(os.path.join(where, n), encoding="utf-8"))
    stars = load("stars.6.json")["features"] + [MIRA]
    names, lines = load("starnames.json"), load("constellations.lines.json")["features"]
    cons = []                           # Serpens comes twice: its head and its tail
    for c in load("constellations.json")["features"]:
        if c["id"] not in [x["id"] for x in cons]:
            cons.append(c)
    number = {c["id"]: i for i, c in enumerate(cons)}
    assert len(cons) == 88, len(cons)
    place = {tuple(s["geometry"]["coordinates"]): s["id"] for s in stars}

    def star_at(p):
        p = tuple(p)
        if p in place:
            return place[p]
        q = min(place, key=lambda q: abs(q[0] - p[0]) + abs(q[1] - p[1]))
        assert abs(q[0] - p[0]) + abs(q[1] - p[1]) < 0.05, p
        return place[q]
    paths = [[star_at(p) for p in path] for c in lines for path in c["geometry"]["coordinates"]]
    wanted = {i for p in paths for i in p} | {
        s["id"] for s in stars if s["properties"]["mag"] <= LIMIT}
    table = sorted((s for s in stars if s["id"] in wanted),
                   key=lambda s: (s["properties"]["mag"], s["id"]))
    rank = {s["id"]: i for i, s in enumerate(table)}
    data, title = [], []
    for s in table:
        n, p = names.get(str(s["id"]), {}), s["properties"]
        bv = float(p["bv"] or 0.5)
        colour = 0 if bv < 0 else 1 if bv < 0.5 else 2 if bv < 1.1 else 3
        c = {"Ser1": "Ser", "Ser2": "Ser"}.get(n.get("c"), n.get("c"))
        if s is MIRA:
            n, c = {"name": "Mira", "bayer": "ο"}, "Cet"
        c = c if c in number else LOST[s["id"]]
        letter = LETTERS.find(n.get("bayer", "")[:1] or "?") + 1
        data += cells(*s["geometry"]["coordinates"], number[c] << 2 | colour,
                      round(p["mag"] * 10 + 15) << 5 | letter)
        if p["mag"] <= NAMED:
            title.append(n.get("name", ""))
    points = [rank[i] | (0 if k else 0x8000) for p in paths for k, i in enumerate(p)]
    points += [0x8000] * (len(points) % 2)
    pairs = ["$%04X%04X ," % (points[i], points[i + 1]) for i in range(0, len(points), 2)]
    at = [x for c in cons for x in cells(*c["geometry"]["coordinates"], 0, 0)]
    out = (["%d CONSTANT #STARS   %d CONSTANT #NAMED" % (len(table), len(title)),
            "%d CONSTANT #POINTS   88 CONSTANT #CONS" % len(points),
            "CREATE STARS"] + rows(data, 6)
           + ["CREATE CON-AT     // the middle of each constellation"] + rows(at, 6)
           + ["CREATE PATHS      // their lines: stars, + $8000 the first of a line"] + rows(pairs, 6)
           + ["CREATE CON-SHORT"] + ['T," %s"' % "".join(c["id"] for c in cons[i:i + 20])
                                     for i in range(0, 88, 20)]
           + ["CREATE CON-NAMES"] + texts(c["properties"]["la"] for c in cons)
           + ["CREATE GREEK"] + texts(GREEK)
           + ["CREATE STAR-NAMES"] + texts(title) + ["ALIGN"])
    new = []
    for k, i in enumerate(range(0, len(out), 55)):
        new.append('@block title="%s %d" type=part\n%s\n' % (TITLE, k + 1, "\n".join(out[i:i + 55])))
    text = open(fb, encoding="latin-1", newline="").read().replace("\r\n", "\n")
    parts = re.split(r"(?m)^(?=@block )", text)
    mine = [i for i, p in enumerate(parts) if p.startswith('@block title="' + TITLE)]
    first = mine[0]
    shadow = parts[first].partition("@shadow\n")[2]       # its documentation stays
    new[0] += "@shadow\n" + shadow if shadow else ""
    parts = [p for i, p in enumerate(parts) if i not in mine]
    parts[first:first] = new
    open(fb, "w", encoding="latin-1", newline="\n").write("".join(parts))
    print("%d stars, %d names, %d points of lines, %d blocks" % (
        len(table), sum(map(bool, title)), len(points), len(new)))


main()
