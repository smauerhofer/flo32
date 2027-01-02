#!/usr/bin/env python3
"""skytest.py: what SKYVIEW (../gui/lcars/skyview.fb) reckons, tested on the PC: the sun, the
moon and the planets, rising and setting, the map, the names, what is typed. Nothing here
knows the board, and nothing is drawn.

  python tools/skytest.py            (or make test-sky)

The FORTH in Python of timetest.py (with fixed.fb and astro.fb) runs the blocks of
skyview.fb before "SKYVIEW: the picture", and "what is typed". The positions are compared
with those of JPL's Horizons (apparent, geocentric).
"""
import contextlib
import io
import math
import multiprocessing
import os
import random
import traceback

import timetest as t
from filetest import Throw, blocks_of

HERE = os.path.dirname(os.path.abspath(__file__))
SKY = os.path.join(HERE, "..", "..", "gui", "lcars", "skyview.fb")
# JPL Horizons, 2027-01-02: JD (UT), right ascension, declination (of the date, apparent,
# degrees), distance (AU), how much is lit (%); 0 the sun, 1 the moon, 2 .. 8 the planets
JPL = {
    0: """
2433875.71346 145.82708 13.69206 1.01241664 100.00
2436926.52552 271.57486 -23.43377 0.98353542 100.00
2439977.33759 38.10319 14.98250 1.00771616 100.00
2443028.14965 165.40540 6.23515 1.00771256 100.00
2446078.96172 295.05543 -21.44577 0.98351642 100.00
2449129.77378 59.05368 20.39687 1.01240125 100.00
2452180.58585 184.60949 -1.99563 1.00201306 100.00
2455231.39791 317.41162 -16.35144 0.98572035 100.00
2458282.20998 80.94240 23.17374 1.01551720 100.00
2461333.02204 204.24373 -10.09377 0.99606265 100.00
2464383.83411 338.28390 -9.11053 0.98972525 100.00
2467434.64617 103.15218 22.88531 1.01673214 100.00
""",
    1: """
2433875.71346 327.47578 -14.58822 0.00244151 99.97
2436926.52552 191.84935 -3.82661 0.00251451 40.63
2439977.33759 73.44242 26.98243 0.00271115 9.07
2443028.14965 323.02891 -9.46991 0.00261776 96.25
2446078.96172 196.41500 -3.49059 0.00247359 55.99
2449129.77378 67.57187 22.10436 0.00259910 0.50
2452180.58585 319.37193 -19.43091 0.00270859 82.68
2455231.39791 195.40770 -12.25515 0.00249707 71.96
2458282.20998 65.14227 16.92203 0.00243334 1.97
2461333.02204 308.30040 -20.82008 0.00267708 58.19
2464383.83411 192.81171 -2.76905 0.00260580 90.29
2467434.64617 63.38710 25.71971 0.00242496 9.70
""",
    2: """
2433875.71346 164.80432 2.22913 0.69776326 23.17
2436926.52552 252.05154 -21.57236 1.23455717 84.99
2439977.33759 44.77081 17.66295 1.28306766 95.93
2443028.14965 185.46868 -6.51663 0.76154584 31.57
2446078.96172 272.43193 -23.03104 1.18664412 80.30
2449129.77378 66.72095 22.94094 1.28319671 95.14
2452180.58585 205.60183 -14.42457 0.82163326 39.01
2455231.39791 293.02989 -21.86323 1.12560781 74.53
2458282.20998 89.71307 25.04015 1.28973631 94.55
2461333.02204 226.26694 -20.71733 0.87363844 45.23
2464383.83411 313.30926 -18.20329 1.05358400 67.66
2467434.64617 112.53318 23.63945 1.30364754 94.50
""",
    3: """
2433875.71346 166.55546 -1.04106 0.32942419 9.77
2436926.52552 227.15564 -15.10365 0.99648494 68.93
2439977.33759 25.54234 9.11856 1.66563998 97.26
2443028.14965 185.93572 -1.48079 1.55253326 92.71
2446078.96172 341.83410 -8.47821 0.75194851 55.47
2449129.77378 16.21880 5.54218 0.54817381 37.72
2452180.58585 160.61074 9.42946 1.45924162 89.14
2455231.39791 323.31299 -15.97112 1.70236624 99.55
2458282.20998 121.15827 22.41398 1.19262255 76.48
2461333.02204 208.70568 -19.40376 0.27730943 1.52
2464383.83411 297.62473 -20.05298 1.07806582 72.64
2467434.64617 92.88360 23.46402 1.70365678 98.64
""",
    4: """
2433875.71346 121.56645 21.28750 2.47218149 98.28
2436926.52552 253.15870 -22.82703 2.42815545 99.10
2439977.33759 52.07660 19.17869 2.46438788 99.34
2443028.14965 188.14664 -2.94699 2.47275483 98.29
2446078.96172 346.15752 -6.75337 1.79773848 91.94
2449129.77378 135.18311 18.67117 1.68766632 90.88
2452180.58585 282.02743 -25.94810 0.85749956 84.65
2455231.39791 131.45850 22.68967 0.66966922 99.81
2458282.20998 311.44008 -21.79134 0.53930190 92.99
2461333.02204 134.96398 18.46051 1.53091448 89.77
2464383.83411 269.46176 -23.53822 1.63229209 90.36
2467434.64617 71.22919 22.37892 2.27592888 97.06
""",
    5: """
2433875.71346 13.38616 4.08741 4.24411420 99.37
2436926.52552 255.90303 -22.32538 6.26312845 99.95
2439977.33759 148.60733 13.96530 5.04175794 99.18
2443028.14965 59.01586 19.28727 4.66732988 99.03
2446078.96172 296.32479 -21.51304 6.13437835 100.00
2449129.77378 185.08281 -0.59646 4.82704392 99.40
2452180.58585 104.85640 22.55720 5.19086937 99.06
2455231.39791 336.09538 -10.95392 5.91772888 99.90
2458282.20998 222.39879 -15.06136 4.55814472 99.68
2461333.02204 145.20571 14.58248 5.68184418 99.29
2464383.83411 14.38341 4.94058 5.68912211 99.61
2467434.64617 266.69325 -23.09217 4.27362106 99.94
""",
    6: """
2433875.71346 181.20507 1.84350 10.31961369 99.90
2436926.52552 279.23015 -22.61638 11.03813404 100.00
2439977.33759 17.97420 5.19496 10.30923790 99.96
2443028.14965 134.04162 17.90517 9.93906339 99.91
2446078.96172 234.02689 -17.17772 10.40738834 99.82
2449129.77378 332.58049 -12.65146 9.76002478 99.73
2452180.58585 73.90389 20.77756 8.68125732 99.73
2455231.39791 184.87084 0.55498 8.81349436 99.84
2458282.20998 277.49579 -22.38540 9.08214467 99.98
2461333.02204 10.38628 1.52760 8.46855336 99.98
2464383.83411 121.65574 20.69674 8.27237066 99.89
2467434.64617 220.26772 -13.11292 9.34116090 99.80
""",
    7: """
2433875.71346 103.37327 23.21085 19.59219718 99.97
2436926.52552 143.38481 15.26408 17.74957151 99.96
2439977.33759 176.19650 2.49904 17.56813389 99.96
2443028.14965 212.29994 -12.56531 19.16617415 99.96
2446078.96172 254.84510 -22.71501 19.82892476 99.98
2449129.77378 293.76292 -22.11450 18.93954711 99.96
2452180.58585 323.97339 -15.09808 19.24395093 99.97
2455231.39791 355.09720 -2.91494 20.84839702 99.98
2458282.20998 29.38339 11.44285 20.51767366 99.96
2461333.02204 63.18332 20.99671 18.65308055 99.97
2464383.83411 97.23203 23.60248 18.36376546 99.95
2467434.64617 138.21814 16.80081 19.26244367 99.98
""",
    8: """
2433875.71346 196.64670 -5.34047 30.88599474 99.98
2436926.52552 216.69554 -12.69562 30.91386681 99.98
2439977.33759 233.67717 -17.42878 29.35008706 100.00
2443028.14965 249.92341 -20.63573 30.32747270 99.97
2446078.96172 272.10034 -22.31535 31.17128245 100.00
2449129.77378 292.51386 -21.13279 29.52102183 99.98
2452180.58585 308.44547 -18.62328 29.56949472 99.98
2455231.39791 328.14362 -13.33540 30.99123533 100.00
2458282.20998 347.93379 -6.21480 29.83280244 99.97
2461333.02204 2.73914 -0.35872 28.96371089 100.00
2464383.83411 19.49364 6.48451 30.54231738 99.99
2467434.64617 40.23030 13.81837 30.30236902 99.98
""",
}
# the planets with moons (right ascension, declination of 2000, as seen without aberration, degrees)
# and how far their moons are from them (to the east, to the north, arc seconds), on these days (UT)
MOON_DAYS = [2437000.3, 2444321.7, 2451234.1, 2457999.9, 2461408.25, 2466001.4]
MOONS = {
    499: "312.94904 -18.69348 150.90686 15.77316 217.85398 -12.60082 151.05999 13.09181 162.50427 11.02927 57.77682 19.15914",
    599: "271.35533 -23.00835 154.73035 11.89151 2.83496 0.01843 200.94053 -7.63265 148.52305 13.75006 156.34774 10.88878",
    699: "288.24096 -21.89111 174.72016 4.91468 28.34851 9.17261 260.29158 -21.98391 8.33277 0.93059 176.72738 3.74156",
    799: "141.12830 16.00143 233.35293 -18.88703 316.72981 -17.21224 26.12108 10.16792 59.79606 20.39416 121.38172 20.83705",
    899: "217.69631 -12.94936 262.40548 -21.87533 305.30850 -19.18535 344.36913 -7.67891 1.79439 -0.72257 31.45663 10.89266",
    401: "5.9 0.3 13.5 -5.4 10.6 -7.2 -4.8 1.0 14.0 -4.1 6.6 4.2",
    402: "-10.9 -3.4 -42.7 5.0 -3.2 14.5 3.0 -5.2 34.5 -9.2 -16.5 -13.3",
    501: "-46.2 -5.3 -100.9 44.7 88.4 41.0 40.9 -21.8 -110.9 44.4 21.0 -10.5",
    502: "96.2 -3.4 114.6 -51.2 18.6 15.0 -127.3 58.8 -138.1 57.8 19.7 -9.6",
    503: "-123.8 -12.2 -136.8 63.7 179.1 91.0 219.2 -95.2 -283.4 114.3 -213.6 93.3",
    504: "-148.4 -22.0 -75.3 20.8 -191.3 -105.1 167.4 -53.8 -478.1 188.1 30.1 -19.8",
    601: "-2.5 -9.2 -30.6 -1.7 -19.6 -3.3 24.8 1.7 5.3 2.8 -20.8 -1.9",
    602: "24.2 5.7 -37.1 -2.9 -26.9 -4.8 -8.4 15.2 22.4 -4.3 -31.9 -2.4",
    603: "1.9 -15.4 20.5 1.3 21.0 -10.4 23.1 -17.4 -17.2 5.1 33.5 2.9",
    604: "-48.9 6.6 47.1 3.5 44.9 -8.6 -22.0 -20.4 -31.0 6.9 42.2 2.8",
    605: "25.7 24.1 27.7 1.3 -41.6 17.7 -56.1 -18.2 -70.9 1.3 38.2 4.3",
    606: "66.3 -66.9 -124.8 -10.4 -158.6 -11.2 23.3 -77.5 -86.1 -12.5 -5.4 -3.6",
    607: "-215.9 22.5 214.6 16.5 72.8 58.5 -195.9 68.4 -190.6 14.5 99.6 8.6",
    608: "77.0 -85.6 257.2 28.1 -305.7 25.0 474.3 -101.8 -255.8 -132.6 398.0 -105.1",
    701: "-5.8 -11.8 11.6 -7.4 -5.8 8.7 -5.1 -9.6 12.4 -5.4 -2.1 13.1",
    702: "9.3 -4.8 6.8 -18.9 8.6 -10.8 -4.3 18.5 -4.5 -19.2 13.9 -0.7",
    703: "17.1 11.1 -26.5 17.1 -16.1 2.8 -1.5 30.9 -4.7 -31.8 -2.1 30.6",
    704: "-20.9 -27.9 40.0 7.8 -8.2 -32.9 -26.9 15.4 -34.7 -23.9 -9.2 -39.0",
    801: "-6.8 14.9 -14.1 4.8 -0.9 12.1 12.4 1.1 9.6 3.2 -0.1 6.7",
}
MOST = [1.5, 6, 2, 2, 3.5, 2.5, 3.5, 3, 2]      # arc minutes, for each body
f = t.f


def words():
    """What timetest's FORTH does not have."""
    ds = f.ds

    def d(name, fn):
        f.w[name] = ("p", fn)

    def two_store():
        a, x2, x1 = ds.pop(), ds.pop(), ds.pop()
        f.put(a, x2)
        f.put(a + 4, x1)

    line = f.allot(128)

    def parse():                        # not at HERE: T," copies it there
        b = f.until(chr(ds.pop())).encode("latin-1")
        f.m[line:line + len(b)] = b
        ds.extend((line, len(b)))

    def less():
        b, a = t.dbl(ds[-2:]), t.dbl(ds[-4:-2])
        del ds[-4:]
        ds.append(-1 if a < b else 0)
    d("GUI", lambda: None)
    d("ABS", lambda: ds.append(abs(ds.pop())))
    d("2!", two_store)
    d("PARSE", parse)
    d("D<", less)

    def two_variable():
        f.w["CREATE"][1]()
        f.allot(8)
    d("2VARIABLE", two_variable)
    d("VARIABLE", two_variable)
    f.evaluate("""
: UPC ( c -- C )  DUP [CHAR] a [CHAR] z 1+ WITHIN IF 32 - THEN ;
: WORD-LEN ( a n -- k )
    DUP 0 ?DO OVER I + C@ BL = IF 2DROP I UNLOOP EXIT THEN LOOP NIP ;
""")


def load():
    words()
    on = False
    f.evaluate("CREATE GOT 20 ALLOT : P-LINE DROP GOT 12 + ! GOT 8 + ! GOT 4 + ! GOT ! ;")

    def hline():
        x0, x1, y, c = f.ds[-4:]
        del f.ds[-4:]
        assert 80 <= x0 <= x1 <= 447 and 32 <= y <= 399, (x0, x1, y)
        for x in range(x0, x1 + 1):
            SCREEN[x, y] = c
    f.w["P-HLINE"] = ("p", hline)
    # the colours: 1 .. 5 and a level, as two digits
    f.evaluate("10 CONSTANT YELLOW 20 CONSTANT ORANGE 30 CONSTANT RED 40 CONSTANT PEACH 50 CONSTANT MINT"
               " 60 CONSTANT BLUE : SHADE + ; : FULL 8 + ;")
    for title, text in blocks_of(SKY):
        on = on or title == "SKYVIEW: the place, texts"
        if title == "SKYVIEW: the picture":
            on = False
        if title == "SKYVIEW: what is typed":    # without ASK$ and the drawing
            text = text[text.index("// DATE:"):]
        elif not on:
            continue
        f.evaluate("\n".join(x for x in text.split("\n") if "NEEDED" not in x and "[IF]" not in x))
    assert not f.ds, f.ds


def angle(x):
    return (x & 0xFFFFFFFF) / 2 ** 32 * 360


def apart(a, b, c, d):
    """Two places on the sphere, in arc minutes."""
    a, b, c, d = map(math.radians, (a, b, c, d))
    x = math.sin(b) * math.sin(d) + math.cos(b) * math.cos(d) * math.cos(a - c)
    return math.degrees(math.acos(max(-1, min(1, x)))) * 60


def bodies():
    for k, text in JPL.items():
        worst = 0
        for line in text.split("\n")[1:-1]:
            jd, ra, dec, r, lit = map(float, line.split())
            a, b = t.do("%s %d OBJECT" % (t.put(t.F(line.split()[0])), k))
            far = t.do("FAR @")[0] / 2 ** 24 * (6378.14 / 149597870.7 if k == 1 else 1)
            off = apart(angle(a), angle(b), ra, dec)
            worst = max(worst, off)
            t.check("body %d at JD %s, arc minutes" % (k, jd), off, 0, MOST[k])
            t.check("its distance", far / r, 1, 0.004)
            t.check("its parallax", angle(t.do("PARALLAX @")[0]) * 3600,
                    math.degrees(math.asin(6378.14 / 149597870.7 / r)) * 3600, 20 if k == 1 else 0.2)
        print("  %-8s %.1f arc minutes at most" % (t.said("BODIES %d NTH TYPE" % k), worst))


def stars():
    for name, ra, dec, mag in [                  # J2000, Hipparcos
            ("Sirius", (6, 45, 8.9), (-16, 42, 58), -1.44), ("Vega", (18, 36, 56.3), (38, 47, 1), 0.03),
            ("Polaris", (2, 31, 49.1), (89, 15, 51), 1.97), ("Canopus", (6, 23, 57.1), (-52, 41, 45), -0.62)]:
        t.do('S" %s" LOOK-UP NUM# !' % name)
        k = t.do("NUM# @")[0] - 9
        a, b = t.do("%d STAR POSITION" % k)
        s = -1 if dec[0] < 0 else 1
        t.check(name, apart(angle(a), angle(b), (ra[0] + ra[1] / 60 + ra[2] / 3600) * 15,
                            dec[0] + s * (dec[1] / 60 + dec[2] / 3600)) * 60, 0, 2)
        t.check(name + ", magnitude", t.do("%d MAG" % k)[0] / 10 - 1.5, mag, 0.051)
    for text, want in [("ve", 3), ("MOON", 1), ("nothing", -1), ("m", 1), ("mars", 4)]:
        t.check("LOOK-UP " + text, t.do('S" %s" LOOK-UP' % text), [want])
    for text, star in [("lyra", "Vega"), ("Orion", "Rigel"), ("ursa min", "Polaris"), ("vulp", "")]:
        k = t.do('S" %s" LOOK-UP' % text)[0] - 9
        t.check(text, t.said("%d STAR-NAME ?DUP IF TYPE ELSE DROP THEN ;".join((": X ", " X")) % k), star)
        t.check(text, t.said("CON-NAMES %d CON-OF NTH TYPE" % k).lower().startswith(text.lower()), True)
    t.check("Rigel", t.said('S" Rigel" LOOK-UP 9 - LETTER-OF TYPE'), "Beta")
    n = t.do("#STARS")[0]
    t.check("sorted", all(t.do("%d MAG" % i)[0] <= t.do("%d MAG" % (i + 1))[0] for i in range(n - 1)), True)


def place(lat, lon):
    t.do("%d LATITUDE ! %d LONGITUDE ! 430 HEIGHT !" % (round(lat / 360 * 2 ** 32), round(lon / 360 * 2 ** 32)))


def rising():
    place(47.2, 7.4)
    # Grenchen, 2027-01-02: the sun rises at 8:14, sets at 16:51, is highest at 12:34 (CET)
    t.do("0 PICKED ! 0 0 0 0 2 1 2027 DATE>JD SHOWN-JD 2! RISES!")
    for i, (h, m) in enumerate([(7, 14), (11, 34), (15, 51)]):
        flag, hi, lo = t.do("RISES %d + DUP @ SWAP CELL+ DUP @ SWAP CELL+ @" % (12 * i))
        x = float(t.dbl([lo, hi]) - t.F("2461407.5")) * 24
        t.check("the sun's %d" % i, x, h + m / 60, 0.05)
    random.seed(1)
    for lat in (47.2, -33.9, 0.5, 68):
        place(lat, 7.4)
        for _ in range(8):
            jd = t.F(random.randrange(2455000 << 32, 2470000 << 32), 1 << 32)
            k = random.choice([0, 1, 1, 1, 3, 6, 9, 12, 20, 300])
            t.do("%d PICKED ! %s SHOWN-JD 2!" % (k, t.put(jd)))
            high = lambda x: t.do("%s 2DUP %d OBJECT >R >R 2DUP LST R> - R> SWAP LATITUDE @ TILTED DROP"
                                  " -ROT 2DROP" % (t.put(x), k))[0]
            edge = t.do("SHOWN-JD 2@ %d OBJECT 2DROP %d EDGE" % (k, k))[0]
            for way in (-1, 1):
                r = t.do("%d NEXT-ONE" % way)
                if r[-1]:
                    x = t.dbl(r[:2])
                    what = "%d at %.3f from %s, way %d" % (k, jd, lat, way)
                    t.check(what, -0.0001 <= x - jd < 1.1, True)
                    t.check(what + ": the altitude", angle(high(x) - edge + 2 ** 31) - 180, 0, 0.03)
                    t.check(what + ": the way", (high(x + t.F(1, 500)) - high(x)) * way < 0, True)
                else:                            # always up, or never
                    ups = [high(jd + t.F(i, 24)) > edge for i in range(24)]
                    t.check("%d at %.3f from %s is always up, or never" % (k, jd, lat),
                            sum(u == bool(r[0]) for u in ups) >= 22, True)


def the_map():
    """A star on the map, against ALTAZ and the formula of the projection."""
    random.seed(2)
    t.do("0 PRESSURE !")
    for lat, lon in [(47.2, 7.4), (-33.9, 151.2), (89, 0), (0, -70)]:
        place(lat, lon)
        t.do("JD %.4f SHOWN-JD 2! DOTS!" % random.uniform(2455000, 2470000))
        for i in [random.randrange(1041) for _ in range(60)] + [-1, -2, -3, -4]:
            k = i + 9 if i >= 0 else -i
            alt, az = t.do("SHOWN-JD 2@ %d OBJECT SHOWN-JD 2@ ALTAZ" % k)
            x, y = t.do("%d DOT-OF DUP @ SWAP CELL+ @" % k)
            if abs(alt) < 1 << 20:
                continue
            t.check("below the horizon", x == -1 << 31, alt < 0)
            if alt > 0:
                r = 172 * math.tan(math.radians(90 - angle(alt)) / 2)
                t.check("x", x, 264 - r * math.sin(math.radians(angle(az))), 1.1)
                t.check("y", y, 216 - r * math.cos(math.radians(angle(az))), 1.1)
        # zoomed: what is selected is in the middle, the rest the same, larger
        xy = lambda k: tuple(t.do("%d DOT-OF DUP @ SWAP CELL+ @" % k))
        up = [k for k in range(1, 400) if xy(k)[0] != -1 << 31]
        for level, size in enumerate([172, 258, 344, 516, 688, 1032, 1376] + [1376 << i for i in range(1, 11)]):
            if not level:
                continue
            def flat(k):
                alt, az = map(angle, t.do("SHOWN-JD 2@ %d OBJECT SHOWN-JD 2@ ALTAZ" % k))
                r = size * math.tan(math.radians(90 - alt) / 2)
                return -r * math.sin(math.radians(az)), -r * math.cos(math.radians(az))
            k, *others = random.sample([k for k in up if k > 8], 7)
            t.do("%d LEVEL ! %d PICKED ! DOTS!" % (level, k))
            t.check("in the middle", xy(k), (264, 216))
            a = flat(k)
            for o in others:
                b = flat(o)
                t.check("x, zoomed", xy(o)[0], 264 + b[0] - a[0], 2.2 + size / 2e5)
                t.check("y, zoomed", xy(o)[1], 216 + b[1] - a[1], 2.2 + size / 2e5)
        t.do("0 LEVEL !")
    t.do("1013 PRESSURE !")


def zoomed():
    """Lines cut at the map's edges, against the line itself."""
    random.seed(3)
    for _ in range(1500):
        x0, x1 = (random.randrange(-3000, 3500) if random.random() < .5 else random.randrange(0, 530) for _ in "01")
        y0, y1 = (random.randrange(-3000, 3500) if random.random() < .5 else random.randrange(0, 440) for _ in "01")
        t.do("-1 GOT ! %d %d %d %d V-LINE" % (x0, y0, x1, y1))
        got = t.do("GOT @ GOT 4 + @ GOT 8 + @ GOT 12 + @")
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        # the part inside, by 4 points a pixel
        on = [(x0 + (x1 - x0) * i / (4 * n), y0 + (y1 - y0) * i / (4 * n)) for i in range(4 * n + 1)]
        on = [p for p in on if 80 <= p[0] <= 447 and 32 <= p[1] <= 399]
        if got[0] == -1:
            # it may graze a corner by less than a pixel, or touch it
            deep = max((min(p[0] - 80, 447 - p[0], p[1] - 32, 399 - p[1]) for p in on), default=0)
            t.check("nothing to draw, pixels inside", deep, 0, 1)
            continue
        t.check("inside", all(80 <= got[i] <= 447 and 32 <= got[i + 1] <= 399 for i in (0, 2)), True)
        if len(on) >= 12:
            for i, p in ((0, on[0]), (2, on[-1])):
                # a flat line meets the edge within a pixel, measured across it
                across = abs((got[i] - x0) * (y1 - y0) - (got[i + 1] - y0) * (x1 - x0)) / math.hypot(x1 - x0, y1 - y0)
                t.check("on the line", across, 0, 1.5)
                t.check("its end", math.dist((got[i], got[i + 1]), p), 0,
                        3 + 2 * n / max(1, min(abs(x1 - x0), abs(y1 - y0))))


SCREEN = {}


def discs():
    """Sizes, phases, Saturn's rings: painted here, against the exact shapes."""
    for n in [0, 1, 2, 3, 99, 1 << 30, (1 << 32) - 1, (1 << 32) + 5, 123456789012, (1 << 42) - 1]:
        got = t.do("%s ROOT" % " ".join(str(x - (x >> 31 << 32)) for x in (n & 0xFFFFFFFF, n >> 32)))[0] & 0xFFFFFFFF
        t.check("ROOT %d" % n, got, math.isqrt(n), 0 if n < 1 << 32 else 1)
    vec = lambda a: [x / 2 ** 30 for x in t.do("%s DUP @ SWAP CELL+ DUP @ SWAP CELL+ @" % a)]
    dot = lambda a, b: sum(x * y for x, y in zip(a, b))
    place(47.2, 7.4)
    # how much is lit, against JPL
    t.do("0 LEVEL !")
    for k in range(1, 9):
        for line in JPL[k].split("\n")[1:-1]:
            w = line.split()
            t.do("JD %s SHOWN-JD 2! 0 BODY-DOT %d BODY-DOT" % (w[0], k))
            t.check("body %d at %s, lit %%" % (k, w[0]), (1 + t.do("%d PHASE" % k)[0] / 2 ** 30) * 50, float(w[4]), 1.5)
    f.evaluate(": PN 3 0 DO POLE TURNED I 12 * + ALONG POLE-NOW I CELLS + ! LOOP POLE-NOW ;")
    # Saturn: how far the rings are open (the middle of the earth), degrees
    for day, want in [("16 10 2017", 27.0), ("23 3 2025", 0.0), ("1 4 2003", -26.6)]:
        t.do("0 0 0 0 %s DATE>JD SHOWN-JD 2! DOTS! 0 0 0 0 %s DATE>JD 6 OBJECT 2DROP" % (day, day))
        n = vec("PN")
        t.check("Saturn's rings " + day, -math.degrees(math.asin(dot(n, vec("6 AIM")))), want, 0.6)
    # painted
    for day, hours, k, level in [("2 1 2027", 18, 6, 16), ("16 10 2017", 16, 6, 16), ("1 4 2003", 18, 6, 15),
                                 ("2 1 2027", 7, 1, 10), ("18 1 2027", 21, 1, 9), ("12 1 2027", 17, 1, 8),
                                 ("2 1 2027", 7, 3, 16), ("2 1 2027", 2, 5, 16), ("2 1 2027", 12, 0, 9)]:
        t.do("%d PICKED ! %d LEVEL ! 0 0 0 %d %s DATE>JD SHOWN-JD 2! DOTS!" % (k, level, hours, day))
        what = "body %d, %s %dh, level %d" % (k, day, hours, level)
        b, sun = vec("%d AIM" % k), vec("0 AIM")
        t.check(what + " is up", b[2] > 0, True)
        size = t.do("SCALE")[0]
        km = [695700, 1737.4, 2439.7, 6051.8, 3396, 71492, 60268][k]
        far = t.do("%d CELLS FARS + @" % k)[0] / 2 ** 24 * (6378.137 if k == 1 else 149597870.7)
        r = km / far * size / (1 + b[2])
        t.check(what + ": its radius", t.do("%d TRUE-SIZE" % k)[0] / 16, r, r * 0.003 + 0.1)

        def toward(v):                  # by a small step along the way there
            e = 1e-5
            q = [x + e * y for x, y in zip(b, v)]
            s = math.sqrt(dot(q, q))
            flat = lambda p: (-p[0] / (1 + p[2]), -p[1] / (1 + p[2]))
            (x0, y0), (x1, y1) = flat(b), flat([x / s for x in q])
            s = math.hypot(x1 - x0, y1 - y0)
            return (x1 - x0) / s, (y1 - y0) / s
        SCREEN.clear()
        t.do("%d DRAW-BODY" % k)
        wrong = near = 0
        lit = t.do("%d TINT" % k)[0]
        if k == 6:
            n = vec("PN")
            open_ = -dot(n, b)
            px, py = toward(n)
            flat_ = math.sqrt(open_ ** 2 + 0.902 ** 2 * (1 - open_ ** 2))
        elif k:
            px, py = toward(sun)
            phase = t.do("%d PHASE" % k)[0] / 2 ** 30

        def shape(x, y):                # the colour at a point, None: the sky
            d = math.hypot(x, y) / r
            if k == 0:
                return lit if d <= 1 else None
            v = (x * px + y * py) / r
            u = (y * px - x * py) / r
            if k < 6 and k != 6:
                if d > 1:
                    return None
                return lit if v > -phase * math.sqrt(max(0, 1 - u * u)) else 0x20
            o = max(abs(open_), 0.5 / r)
            ring = math.hypot(u, v / o)
            c = (42 if 1.239 < ring < 1.526 else 48 if 1.526 < ring < 1.951 else
                 45 if 2.027 < ring < 2.269 else None)
            ball = math.hypot(u, v / flat_) <= 1
            if ball and not (c and v * open_ < 0):
                return lit
            return c
        for y in range(32, 400):
            for x in range(80, 448):
                want = shape(x - 264, y - 216)
                if SCREEN.get((x, y)) != want:
                    # right if it is so within a pixel from here
                    if any(shape(x - 264 + i * .6, y - 216 + j * .6) == SCREEN.get((x, y))
                           for i in (-2, -1, 0, 1, 2) for j in (-2, -1, 0, 1, 2)):
                        near += 1
                    else:
                        wrong += 1
        t.check(what + ": pixels wrong", wrong, 0, 5)      # where a phase is thinner than a pixel
        print("  %s: %.1f pixels radius, %d painted, %d at the edges" % (what, r, len(SCREEN), near))
    t.do("0 LEVEL !")


def moons():
    """Where the moons are beside their planets, against JPL."""
    numbers = [m for m in MOONS if m % 100 != 99]
    place(47.2, 7.4)
    vec = lambda a: [x / 2 ** 30 for x in t.do("%s DUP @ SWAP CELL+ DUP @ SWAP CELL+ @" % a)]
    for n, m in enumerate(numbers):
        t.do("%d MOON!" % n)
        mine = t.do("MOON0 %d +" % n)[0]
        k = t.do("0 MF")[0]
        t.check("the planet of %d" % m, k, m // 100)
        name = t.said("MOON-NAMES %d NTH TYPE" % n)
        worst = 0
        for day, at in enumerate(MOON_DAYS):
            p = [math.radians(float(x)) for x in MOONS[k * 100 + 99].split()[2 * day:2 * day + 2]]
            want = [float(x) for x in MOONS[m].split()[2 * day:2 * day + 2]]
            t.do("JD %s SHOWN-JD 2! TURN-SKY %d BODY-DOT %d THEN!" % (at, k, k))
            far = t.do("M-AIM! %d CELLS FARS + @ M-ANGLE M-FAR @ U30*" % k)[0] / 2 ** 30
            v = [x * far * 206264.8 for x in vec("M-AIM")]
            east = (-math.sin(p[0]), math.cos(p[0]), 0)
            north = (-math.sin(p[1]) * math.cos(p[0]), -math.sin(p[1]) * math.sin(p[0]), math.cos(p[1]))
            off = math.hypot(sum(a * b for a, b in zip(v, east)) - want[0],
                             sum(a * b for a, b in zip(v, north)) - want[1])
            worst = max(worst, off)
            t.check("%s at JD %s, arc seconds" % (name, at), off, 0, 6 if m == 607 else 1.5)
            # on the map: as the sky lies there, zoomed
            t.do("%d PICKED ! 16 LEVEL ! CENTRE %d THEN!" % (k, k))
            b = vec("%d AIM" % k)
            b_up = b[2] > 0.1
            if b_up:
                x, y, behind = t.do("%d CELLS FARS + @ M-ANGLE %d M-PLACE" % (k, k))
                there = x - 264, y - 216
                e = [vec("TURNED %d +" % i) for i in (0, 12, 24)]
                w = [sum(a * c for a, c in zip(vec("M-AIM"), r)) * far for r in e]
                q = [i + j for i, j in zip(b, w)]
                s = math.sqrt(sum(i * i for i in q))
                size = t.do("SCALE")[0]
                flat = lambda v: (-size * v[0] / (1 + v[2]), -size * v[1] / (1 + v[2]))
                (x0, y0), (x1, y1) = flat(b), flat([i / s for i in q])
                t.check(name + " on the map, pixels", math.dist((x - 264, y - 216), (x1 - x0, y1 - y0)), 0,
                        2 + math.hypot(x1 - x0, y1 - y0) / 300)
                t.check(name + " behind", behind > 0, sum(i * j for i, j in zip(w, b)) > 0)
            # as OBJECT has it, beside its planet, in 2000's coordinates
            a, b = t.do("SHOWN-JD 2@ %d OBJECT SHOWN-JD 2@ DATE>J2000" % k)
            c, d = t.do("SHOWN-JD 2@ %d OBJECT SHOWN-JD 2@ DATE>J2000" % mine)
            turn = lambda x: (x + 2 ** 31) % 2 ** 32 - 2 ** 31
            off = math.hypot(turn(c - a) / 2 ** 32 * 1296000 * math.cos(math.radians(angle(b))) - want[0],
                             turn(d - b) / 2 ** 32 * 1296000 - want[1])
            t.check("%s, OBJECT at JD %s, arc seconds" % (name, at), off, 0, 6 if m == 607 else 2)
            # selected: in the middle, its planet beside it
            t.do("%d PICKED ! 16 LEVEL ! CENTRE %d BODY-DOT %d MOON-DOT" % (mine, k, mine))
            x, y = t.do("%d DOT-OF DUP @ SWAP CELL+ @" % mine)
            px, py = t.do("%d DOT-OF DUP @ SWAP CELL+ @" % k)
            if px != -1 << 31:
                t.check(name + " selected, in the middle", (x, y), (264, 216))
                if b_up:
                    t.check("its planet", math.dist((264 - px, 216 - py), there), 0, 3)
            t.do("0 LEVEL ! 1 PICKED !")
        t.check("LOOK-UP " + name, t.do('S" %s" LOOK-UP' % name), [mine])
        print("  %-10s %.1f arc seconds at most" % (name, worst))


# the ISS: its orbit as CelesTrak published it on 2027-01-02, and JPL's Horizons for the days
# after: JD (UT), x y z (km, from the earth's middle, 2000); then from Greenwich (51.4779
# degrees north, 46 m): JD, azimuth, altitude (degrees, without air), distance (km)
TLE = ("1 25544U 98067A   27002.43914622  .00006966  00000+0  12941-3 0  9998",
       "2 25544  51.6330  33.8435 0006275 194.7000 165.3807 15.50108518602649")
ISS_AT = """
2461408.000000000 6134.1 2277.3 -1853.3
2461408.102083333 -5234.6 -4230.4 -913.3
2461408.204166667 2981.1 5066.9 3406.8
2461408.306250000 104.0 -4591.4 -5010.0
2461408.408333333 -3144.4 2941.0 5247.9
2461408.510416667 5405.0 -543.5 -4090.8
2461408.612500000 -6236.2 -1975.0 1818.8
2461408.714583333 5451.8 3955.6 921.6
2461408.816666667 -3200.2 -4907.8 -3440.1
2461408.918750000 129.3 4584.3 5007.9
2461409.020833333 3026.1 -3083.3 -5249.3
2461409.122916667 -5374.9 805.1 4066.9
2461409.225000000 6342.9 1659.0 -1805.6
2461409.327083333 -5624.7 -3683.4 -962.5
2461409.429166667 3447.8 4733.5 3445.8
2461409.531250000 -319.7 -4563.2 -5026.3
2461409.633333333 -2873.3 3223.4 5237.8
2461409.735416667 5353.1 -1066.3 -4055.4
2461409.837500000 -6415.0 -1350.0 1768.1
2461409.939583333 5810.6 3391.4 975.5
2461410.041666667 -3646.2 -4555.1 -3480.9
2461410.143750000 544.8 4534.1 5025.9
2461410.245833333 2745.8 -3352.8 -5237.7
2461410.347916667 -5300.7 1322.3 4029.3
2461410.450000000 6490.0 1027.9 -1750.4
2461410.552083333 -5953.9 -3105.5 -1019.1
2461410.654166667 3870.0 4359.8 3490.2
2461410.756250000 -727.6 -4495.4 -5044.5
2461410.858333333 -2585.4 3477.4 5225.7
2461410.960416667 5256.1 -1578.5 -4014.5
2461411.062500000 -6532.2 -715.1 1710.0
2461411.164583333 6107.2 2800.0 1036.8
2461411.266666667 -4046.3 -4164.9 -3527.0
2461411.368750000 942.4 4446.2 5045.7
2461411.470833333 2450.1 -3594.0 -5224.0
2461411.572916667 -5182.3 1827.4 3986.1
2461411.675000000 6575.4 390.0 -1687.8
2461411.777083333 -6220.2 -2503.8 -1083.1
2461411.879166667 4244.6 3952.0 3539.9
2461411.981250000 -1116.0 -4391.8 -5064.4
"""
ISS_SEEN = """
2461408.400000000 161.477 9.578 1527
2461408.466666667 212.804 25.742 871
2461408.533333333 265.890 20.893 1007
2461408.600694444 275.456 23.642 924
2461408.668055556 247.542 18.307 1089
2461408.736111111 219.268 2.729 2060
2461409.430555556 224.815 0.570 2298
2461409.497916667 258.000 3.387 2018
2461409.564583333 278.026 0.256 2339
2461409.572222222 101.952 -0.549 2415
2461409.638888889 135.229 0.565 2282
2461410.333333333 140.976 2.833 2066
2461410.401388889 113.026 18.586 1086
2461410.468750000 84.688 24.073 914
2461410.536111111 94.054 21.139 996
2461410.602777778 147.492 25.888 862
2461410.669444445 198.742 9.491 1521
2461411.366666667 150.051 15.936 1190
2461411.434027778 130.047 52.618 525
2461411.500694444 283.014 69.561 451
2461411.568055556 205.564 58.697 489
2461411.635416667 202.779 16.133 1173
"""


def iss_by_steps(places, first, days):
    """For each place when the ISS appears next, is highest, is gone: each 5 seconds of all
    the days looked at, with formulas of its own (the same theory, in floating point)."""
    one, two = TLE
    sin, cos, tau, rad = math.sin, math.cos, 2 * math.pi, math.radians
    epoch = 2461406.5 - 1 + float(one[20:32])
    drag, j2, j3 = float("0" + one[34:43]), 0.001082616, -0.00000253881
    inc, node, peri, anom = (rad(float(two[a:b])) for a, b in ((8, 16), (17, 25), (34, 42), (43, 51)))
    ecc, n = float("0." + two[26:33]), float(two[52:63])
    c, s = cos(inc), sin(inc)
    a = (17.0435703 / n) ** (2 / 3)
    p = a * (1 - ecc ** 2)
    k, k2 = 0.75 * j2 / p ** 2 * n, 0.5 * j2 / p
    found = [None] * len(places)
    for step in range(int(days * 17280)):
        jd = first + step / 17280
        d = jd - epoch
        w = peri + tau * k * (5 * c * c - 1) * d
        m = anom + tau * (n * d + drag * d * d)
        ax, ay = ecc * cos(w), ecc * sin(w) - 0.5 * j3 / j2 * s / p
        e = m + w
        for _ in range(3):
            e = m + w + ax * sin(e) - ay * cos(e)
        half = (ax * sin(e) - ay * cos(e)) / 2
        u = math.atan2(sin(e) - ay - ax * half, cos(e) - ax + ay * half)
        r = a * (1 - ax * cos(e) - ay * sin(e)) * (1 - 1.5 * k2 / p * (3 * c * c - 1)) \
            + 0.5 * k2 * s * s * cos(2 * u)
        o = node - tau * 2 * k * c * d + 1.5 * k2 / p * c * sin(2 * u)
        i = inc + 1.5 * k2 / p * c * s * cos(2 * u)
        u -= 0.25 * k2 / p * (7 * c * c - 1) * sin(2 * u)
        x = (r * (cos(u) * cos(o) - sin(u) * cos(i) * sin(o)),
             r * (cos(u) * sin(o) + sin(u) * cos(i) * cos(o)), r * sin(u) * sin(i))
        g = rad(357.528 + 0.9856003 * (jd - 2451545))
        sl = rad(280.460 + 0.9856474 * (jd - 2451545) + 1.915 * sin(g) + 0.020 * sin(2 * g))
        sun = cos(sl), sin(sl) * cos(rad(23.436)), sin(sl) * sin(rad(23.436))
        along = sum(p * q for p, q in zip(x, sun))
        lit = along > 0 or r * r - along * along > 1
        for z, (lat, lon) in enumerate(places):
            if found[z] and found[z][-1]:
                continue
            la, st = rad(lat), rad((280.46061837 + 360.98564736629 * (jd - 2451545) + lon) % 360)
            up = cos(la) * cos(st), cos(la) * sin(st), sin(la)
            if sum(p * q for p, q in zip(x, up)) < 0.9:
                continue
            cc = 1 / math.sqrt(1 - 0.00669438 * sin(la) ** 2)
            way = x[0] - cc * up[0], x[1] - cc * up[1], x[2] - cc * 0.99330562 * up[2]
            high = sum(p * q for p, q in zip(way, up)) / math.hypot(*way)
            seen = high > sin(rad(10)) and lit and sum(p * q for p, q in zip(sun, up)) < -sin(rad(6))
            if seen:
                if not found[z]:
                    found[z] = [jd, jd, jd, high, False]
                found[z][2] = jd
                if high > found[z][3]:
                    found[z][1], found[z][3] = jd, high
            elif found[z]:
                found[z][-1] = True
    return found


# Messier's objects: right ascension (hours), declination (degrees), 2000, from the NGC
DEEP = {1: (5.575, 22.02), 7: (17.898, -34.79), 8: (18.063, -24.38), 13: (16.695, 36.46), 27: (19.993, 22.72),
        31: (0.712, 41.27), 33: (1.564, 30.66), 42: (5.588, -5.39), 44: (8.673, 19.98), 45: (3.790, 24.12),
        51: (13.498, 47.20), 57: (18.893, 33.03), 81: (9.926, 69.07), 87: (12.514, 12.39), 101: (14.053, 54.35),
        104: (12.667, -11.62), 110: (0.673, 41.69)}


def deep():
    place(47, 8)
    for m, (ra, dec) in DEEP.items():
        a, b = t.do("DEEP %d + POSITION" % (8 * m - 8))
        t.check("M%d, arc minutes" % m, apart(angle(a), angle(b), ra * 15, dec), 0, 6)
    for m in range(1, 111):
        t.check("LOOK-UP m%d" % m, t.do('S" m%d" LOOK-UP' % m), t.do("DEEP0 %d +" % (m - 1)))
    for text, m in (("pleiades", 45), ("orion nebula", 42), ("andromeda galaxy", 31), ("sombrero", 104)):
        t.check("LOOK-UP " + text, t.do('S" %s" LOOK-UP' % text), t.do("DEEP0 %d +" % (m - 1)))
    for text in ("m0", "m111", "m4x", "m99999999999"):
        t.check("LOOK-UP " + text, t.do('S" %s" LOOK-UP' % text), [-1])
    t.check("LOOK-UP mars", t.do('S" mars" LOOK-UP'), [4])
    t.check("LOOK-UP tiangong", t.do('S" tiango" LOOK-UP'), t.do("ISS 1+"))
    dot = lambda k: t.do("%s DOT-OF DUP @ SWAP CELL+ @" % k)
    down = -1 << 31
    t.do("JD 2461408.3 SHOWN-JD 2! 1 PICKED ! 0 LEVEL ! DOTS!")     # a January evening
    shown = lambda: [m for m in range(1, 111) if dot("DEEP0 %d +" % (m - 1))[0] != down]
    bright = shown()
    print("  not zoomed: " + " ".join("M%d" % m for m in bright))
    t.check("the bright ones", {31, 42, 45} <= set(bright) and 1 not in bright and 7 not in bright, True)
    t.do("FALSE DEEP? ! DOTS!")
    t.check("hidden", shown(), [])
    t.do("DEEP0 PICKED ! DOTS!")
    t.check("but what is selected", shown(), [1])
    t.do("TRUE DEEP? ! 3 LEVEL ! DOTS!")
    x, y = dot("DEEP0")
    t.check("selected and zoomed: in the middle", max(abs(x - 264), abs(y - 216)), 0, 1)
    t.do("0 LEVEL ! FALSE PLANETS? ! 1 PICKED ! DOTS!")
    t.check("no planets", [dot(k)[0] for k in range(2, 9)], [down] * 7)
    t.do('S" titan" LOOK-UP PICKED ! DOTS!')
    t.check("but the one whose moon is selected", [dot(k)[0] != down for k in range(2, 9)], [k == 6 for k in range(2, 9)])
    t.do("TRUE PLANETS? ! 1 PICKED ! DOTS!")
    t.check("Saturn again", dot(6)[0] != down, True)


def turned():
    """The map turned: each direction at the bottom; never mirrored; discs turned with it."""
    place(47, 8)
    one = 1 << 30
    sides = {"S": (0, -one), "E": (one, 0), "N": (0, one), "W": (-one, 0)}
    at = lambda e, n: t.do("%d %d 0 FLAT" % (e, n))
    t.do("JD 2461408.3 SHOWN-JD 2! 1 PICKED ! 0 LEVEL ! DOTS!")
    dots = lambda: [t.do("%d SPOT DUP @ SWAP CELL+ @" % i) for i in range(0, 1000, 37)]
    tilt = lambda: t.do("0 AIM 5 TOWARD TILT-X @ TILT-Y @")
    first, tilted = dots(), tilt()
    for turn in range(4):
        t.do("%d BOTTOM ! DOTS!" % turn)
        for i, want in enumerate(((264, 388), (92, 216), (264, 44), (436, 216))):
            x, y = at(*sides["SENW"[(turn + i) % 4]])
            t.check("bottom %d, side %d" % (turn, i), max(abs(x - want[0]), abs(y - want[1])), 0, 1)

        def turn_it(x, y):              # a quarter for each step
            for _ in range(turn):
                x, y = y, -x
            return x, y
        for (x, y), (a, b) in zip(first, dots()):
            if x == -1 << 31:
                t.check("still below the horizon", a, x)
            else:
                p, q = turn_it(x - 264, y - 216)
                t.check("a star turned, pixels", math.dist((p, q), (a - 264, b - 216)), 0, 2.1)
        t.check("a disc turned", math.dist(turn_it(*tilted), tilt()) / one, 0, 1e-4)
    t.do("1 BOTTOM ! 5 PICKED ! 4 LEVEL ! JD 2461408.6 SHOWN-JD 2! DOTS!")
    t.check("turned, zoomed: in the middle", max(abs(a - b) for a, b in zip(
        t.do("5 DOT-OF DUP @ SWAP CELL+ @"), (264, 216))), 0, 1)
    t.do("0 BOTTOM ! 0 LEVEL ! 1 PICKED !")


def iss():
    t.do(': L1 S" %s" DROP ; : L2 S" %s" DROP ; L1 L2 ORBIT-IN' % TLE)
    worst = 0
    for line in ISS_AT.split("\n")[1:-1]:
        jd, x, y, z = line.split()
        x, y, z = float(x), float(y), float(z)
        a, b = t.do("%s 2DUP I-AT I-POS DUP @ SWAP CELL+ DUP @ SWAP CELL+ @ SPHERE DROP"
                    " 2SWAP DATE>J2000" % t.put(t.F(jd)))
        r = math.hypot(x, y, z)
        mine = math.hypot(*(v / 2 ** 29 for v in t.do("I-POS DUP @ SWAP CELL+ DUP @ SWAP CELL+ @"))) * 6378.135
        a, b = math.radians(angle(a)), math.radians(angle(b))
        off = math.dist((x, y, z), (mine * math.cos(b) * math.cos(a), mine * math.cos(b) * math.sin(a),
                                    mine * math.sin(b)))
        worst = max(worst, off)
        t.check("the ISS at JD %s, km" % jd, off, 0, 3)
    print("  the ISS  %.1f km at most" % worst)
    place(51.4779, 0.0)
    t.do("46 HEIGHT !")
    worst = 0
    for line in ISS_SEEN.split("\n")[1:-1]:
        jd, az, alt, far = line.split()
        a, b, km = t.do("%s 2DUP ISS OBJECT 2SWAP LST ROT - LATITUDE @ VECTOR DIRECTION I-FAR @"
                        % t.put(t.F(jd)))
        a = (angle(a) + 180) % 360 - 180
        off = apart(angle(b), a, float(az), float(alt)) / 60
        worst = max(worst, off)
        t.check("the ISS from Greenwich at JD %s, degrees" % jd, off, 0, 0.2)
        t.check("its distance", km / 2 ** 29 * 6378.135, float(far), 4)
    print("  from Greenwich %.2f degrees at most" % worst)
    places = [(51.48, 0.0), (46.95, 7.45), (-33.87, 151.21), (40.71, -74.01), (0.0, -78.5)]
    days = 3
    for (lat, lon), want in zip(places, iss_by_steps(places, 2461408.2, days)):
        place(lat, lon)
        t.do("0 HEIGHT !")
        ok = t.do("%s %d NEXT-PASS P-OK @" % (t.put(t.F("2461408.2")), days))[0]
        if want is None:
            print("  at %.1f %.1f it cannot be seen in these days" % (lat, lon))
            t.check("no appearance", ok, 0)
            continue
        t.check("it appears at %.1f %.1f" % (lat, lon), ok, -1)
        got = [float(t.jd("P-TIMES %d + 2@" % (8 * i))) for i in range(3)]
        print("  at %.1f %.1f it appears at JD %.5f for %d s" % (lat, lon, got[0], (got[2] - got[0]) * 86400))
        for x, y, what in zip(got, want, ("appears", "is highest", "is gone")):
            t.check("%s at %.1f %.1f, seconds" % (what, lat, lon), (x - y) * 86400, 0, 12)
        t.check("how high", t.do("P-TOP @")[0] / 2 ** 30, want[3], 0.01)
    t.check("LOOK-UP iss", t.do('S" iss" LOOK-UP'), t.do("ISS"))


def typed():
    t.do("60 ZONE !")
    for text, want in [("2027-01-02 15:20", "2027-01-02 14:20:00.000"), ("2027 7 1", "2027-06-30 23:00:00.000"),
                       ("-1000-02-29 1:0:5", "-1000-02-29 00:00:05.000"), ("2027-02-29", None), ("", None),
                       ("12", None), ("2027-1-1 24:00", None), ("99999999999-1-1", None)]:
        ok = t.do('S" %s" TIME-IN' % text)[0]
        t.check("TIME-IN " + text, bool(ok), want is not None)
        if ok:
            t.check("TIME-IN " + text, t.said("SHOWN-JD 2@ .JD-DATE"), want)
    t.do('S" 47.2 -7.4  430 60" PLACE-IN')
    t.check("PLACE-IN", t.said(".PLACE"), "47.2000 -7.4000 430 60 ")
    for text in ("47.2 7.4 430", "91 7 0 0", "47 181 0 0", "47 x 0 0", "", "47 7 0 900"):
        try:
            t.do('S" %s" PLACE-IN' % text)
            t.check("PLACE-IN " + text, "taken", "refused")
        except Throw:
            f.ds.clear()
            f.rs.clear()
    t.check("still the place", t.said(".PLACE"), "47.2000 -7.4000 430 60 ")


def run(name):
    """A part in its own process: its text, how many wrong."""
    load()
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            globals()[name]()
        except Exception:               # (a Throw does not go through the pool)
            traceback.print_exc(limit=3, file=out)
            t.fails += 1
        print("%-10s %5d checks, %s" % (name, t.checks, "%d WRONG" % t.fails if t.fails else "all right"))
    return out.getvalue(), t.fails


if __name__ == "__main__":
    parts = ["bodies", "stars", "rising", "the_map", "zoomed", "discs", "moons", "deep", "turned", "iss", "typed"]
    wrong = 0
    with multiprocessing.Pool(min(len(parts), max(1, (os.cpu_count() or 2) // 2)),
                              maxtasksperchild=1) as pool:
        for text, n in pool.imap(run, parts, chunksize=1):
            print(text, end="", flush=True)
            wrong += n
    raise SystemExit(wrong > 0)
