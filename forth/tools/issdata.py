#!/usr/bin/env python3
"""issdata.py: the orbits of the space stations, as they are now, for SKYVIEW
(../gui/lcars/skyview.fb): the ISS and Tiangong.

  python tools/issdata.py build/iss.fb [FILE]        (make iss PORT=COM4 sends it, too)

Fetches the two lines (TLE) in which an orbit is published from CelesTrak, or takes them
from FILE, and writes them into a source block. They change each day; what SKYVIEW reckons
with them is right for some days, and too far off after two weeks: fetch them again then.
Nothing but the satellites' numbers is sent.
"""
import datetime
import sys
import urllib.request

URL = "https://celestrak.org/NORAD/elements/gp.php?CATNR=%s&FORMAT=TLE"
STATIONS = {"25544": "the ISS", "48274": "Tiangong"}


def right(line, n, sat):                # the last digit is the sum of the others
    total = sum(int(c) if c.isdigit() else c == "-" for c in line[:68])
    return line.startswith("%d %s" % (n, sat)) and len(line) == 69 and str(total % 10) == line[68]


def main():
    if not 2 <= len(sys.argv) <= 3:
        sys.exit(__doc__)
    out = ['@block title="SKYVIEW: the stations\' orbits" type=doc',
           "The orbits of the space stations (celestrak.org), written by",
           "forth/tools/issdata.py; make iss fetches new ones.", ""]
    for sat, name in STATIONS.items():
        if len(sys.argv) == 3:
            text = open(sys.argv[2]).read()
        else:
            try:
                text = urllib.request.urlopen(URL % sat, timeout=30).read().decode("ascii", "replace")
            except OSError as e:
                sys.exit("issdata: %s: %s" % (URL % sat, e))
        lines = [x.rstrip() for x in text.splitlines()]
        one = [x for x in lines if right(x, 1, sat)]
        two = [x for x in lines if right(x, 2, sat)]
        if len(one) != 1 or len(two) != 1:
            sys.exit("issdata: no orbit of %s in this:\n%s" % (name, text[:300]))
        day = datetime.datetime(2000 + int(one[0][18:20]), 1, 1) + datetime.timedelta(
            days=float(one[0][20:32]) - 1)
        out += ["%s on %s UTC:" % (name, day.strftime("%Y-%m-%d %H:%M")), one[0], two[0], ""]
        print("issdata: " + out[-4])
    with open(sys.argv[1], "w", newline="\n") as f:
        f.write("\n".join(out[:-1]) + "\n")


if __name__ == "__main__":
    main()
