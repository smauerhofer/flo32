#!/usr/bin/env python3
"""timetest.py: the fixed-point numbers (source/fixed.fb) and the calendar and the time for
astronomy (source/astro.fb) tested on the PC. Nothing here knows the board.

  python tools/timetest.py            (or make test-time)

The small FORTH in Python of filetest.py, with the words for doubles, runs the text of
source/fixed.fb and source/astro.fb. Their results are compared with published examples, with the formulas
reckoned exactly here, and with Python's own calendar.
"""
import contextlib
import datetime
import io
import math
import multiprocessing
import os
import random
import sys
from fractions import Fraction as F

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from filetest import Card, Forth, Throw, blocks_of, s32     # noqa: E402

SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "source")
M32, M64 = 0xFFFFFFFF, (1 << 64) - 1
checks = fails = 0


def quot(a, b):                         # rounded toward 0
    return abs(a) // abs(b) * (1 if (a < 0) == (b < 0) else -1)


class Time(Forth):
    """Forth with what astro.fb needs besides: doubles, the clock, numbers out."""
    def prims(self):
        super().prims()
        ds = self.ds
        u = lambda x: x & M32

        def pop():
            return ds.pop()

        def push(x):
            ds.append(s32(x))

        def dpop():
            h = pop()
            x = u(h) << 32 | u(pop())
            return x - (1 << 64) if x >> 63 else x

        def dpush(x):
            push(x)
            push(x >> 32)

        def d(name, f):
            self.w[name] = ("p", f)

        def cell(x, what):              # a quotient that does not fit: an error here
            if not -(1 << 31) <= x <= M32:
                raise SystemExit("timetest: %s: %d does not fit a cell" % (what, x))
            return x

        def div():
            b, a = pop(), pop()
            push(quot(a, b))

        def divmod_():
            b, a = pop(), pop()
            push(a - quot(a, b) * b)
            push(quot(a, b))

        def stars():
            c, b, a = pop(), pop(), pop()
            push(cell(quot(a * b, c), "*/"))

        def fm():
            b, a = pop(), dpop()
            push(a % b)
            push(cell(a // b, "FM/MOD"))

        def um():
            b, a = u(pop()), dpop() & M64
            push(a % b)
            if a // b > M32:
                raise SystemExit("timetest: UM/MOD: does not fit")
            push(a // b)

        def umplus():
            t = u(pop()) + u(pop())
            push(t)
            push(t >> 32)

        def dminus():
            b = dpop()
            dpush(dpop() - b)

        def two_fetch():
            a = pop()
            push(self.at(a + 4))
            push(self.at(a))

        def two_constant():
            v, name = dpop(), self.word()
            self.w[name] = ("f", [("l", s32(v)), ("l", s32(v >> 32))])

        def zero(f):
            w, x = pop(), u(pop())
            self.out.append(f(x, w))

        def dult():
            b = dpop() & M64
            push(-1 if dpop() & M64 < b else 0)
        d("/", div); d("/MOD", divmod_); d("*/", stars)
        d("S>D", lambda: dpush(pop())); d("FM/MOD", fm); d("UM/MOD", um)
        d("UM*", lambda: dpush(u(pop()) * u(pop()))); d("M*", lambda: dpush(pop() * pop()))
        d("UM+", umplus); d("M+", lambda: dpush(pop() + dpop()))
        d("D+", lambda: dpush(dpop() + dpop())); d("D-", dminus)
        d("DNEGATE", lambda: dpush(-dpop())); d("DABS", lambda: dpush(abs(dpop())))
        d("D2*", lambda: dpush(dpop() * 2)); d("D0=", lambda: push(-1 if dpop() == 0 else 0))
        d("D2/", lambda: dpush(dpop() >> 1)); d("DU<", dult); d("GET-CURRENT", lambda: push(0))
        def arshift():
            n = pop()
            push(pop() >> n)
        d("ARSHIFT", arshift)
        d("2@", two_fetch); d("2CONSTANT", two_constant)
        d("<=", lambda: push(-1 if pop() >= pop() else 0))
        d("DIGIT?", lambda: push(-1 if 48 <= pop() <= 57 else 0))
        d("U.R", lambda: zero(lambda x, w: str(x).rjust(w)))
        d(".0R", lambda: zero(lambda x, w: str(x).zfill(w)[-w:]))
        self.w["(.DATE)"] = ("p", lambda: self.out.append(
            "%04d-%02d-%02d" % (pop(), pop(), pop())))
        for n in "DAYS CLOCK CLOCK-JIFFY VSYNC-RATE".split():
            self.w[n] = ("c", self.allot(4))
        self.set("VSYNC-RATE", 60)
        self.set("BASE", 10)


f = Time(Card(1))
for name in ("fixed.fb", "astro.fb"):
    for title, text in blocks_of(os.path.join(SOURCE, name)):
        f.evaluate("\n".join(x for x in text.split("\n")
                             if "[DEFINED]" not in x and "NEEDED" not in x))
    if f.ds:
        sys.exit("timetest: %s leaves %s" % (name, f.ds))


def do(text):
    """The stack a text leaves (emptied)."""
    f.evaluate(text)
    r = f.ds[:]
    f.ds.clear()
    assert not f.rs, text
    return r


def dbl(r):
    lo, hi = r
    return F((hi << 32) + (lo & M32), 1 << 32)


def jd(text):
    return dbl(do(text))


def put(x):
    """A Fraction as the two cells of a double."""
    v = round(x * (1 << 32))
    return "%d %d" % (s32(v), s32(v >> 32))


def said(text):
    f.out.clear()
    do(text)
    return "".join(f.out)


def check(what, got, want, tol=None):
    global checks, fails
    checks += 1
    if got == want if tol is None else abs(got - want) <= tol:
        return
    fails += 1
    print("  WRONG %s: %s, not %s" % (what, got if tol is None else float(got),
                                      want if tol is None else float(want)))


def turns(x):                           # the difference of two angles, the short way
    return (x + F(1, 2)) % 1 - F(1, 2)


def turn(text):
    return F(do(text)[0] & M32, 1 << 32)


def refused(text, n):
    try:
        do(text)
        check(text, "taken", "refused")
    except Throw as e:
        check(text, e.n, n)
        f.ds.clear()
        f.rs.clear()


def fixed():
    ulp = F(1, 1 << 32)
    cut = lambda x: F(quot((x * (1 << 32)).numerator, (x * (1 << 32)).denominator), 1 << 32)
    num = lambda bits: F(random.randrange(-(1 << bits), 1 << bits), 1 << 32)
    for _ in range(4000):
        a, b = num(random.randrange(1, 64)), num(random.randrange(1, 64))
        if abs(a * b) < 1 << 31:
            check("%s F* %s" % (a, b), jd("%s %s F*" % (put(a), put(b))), cut(a * b))
        if b and abs(a / b) < 1 << 31:
            check("%s F/ %s" % (a, b), jd("%s %s F/" % (put(a), put(b))), cut(a / b))
        elif b:
            refused("%s %s F/" % (put(a), put(b)), -11)
        u = random.randrange(1 << 64)
        check("P*", jd("%s %d %d P*" % (put(a), s32(u), s32(u >> 32))), cut(a * F(u, 1 << 64)))
        r = F(math.isqrt(int(abs(a) * (1 << 64))), 1 << 32)
        check("FSQRT %s" % a, jd("%s FSQRT" % put(abs(a))), r)
        check("F>S", do("%s F>S" % put(a / 2)), [math.floor(F(round(a / 2 / ulp), 1 << 32) + F(1, 2))])
    for text, want in [("FIX 1.5 FIX -2.25 F* F.", "-3.375000000 "), ("FIX 2 FSQRT F.", "1.414213562 "),
                       ("FIX 1 FIX 3 F/ F.", "0.333333333 "), ("FIX -7 2 (F.)", "-7.00"),
                       ("FIX 2.5 0 (F.)", "3"), ("FIX 9.996 2 (F.)", "10.00"),
                       ("-5 S>F FIX 2 F/ F.", "-2.500000000 "), ("FIX 0 FSQRT F.", "0.000000000 "),
                       ("FIX .5 F.", "0.500000000 ")]:
        check(text, said(text), want)
    refused("FIX 1 FIX 0 F/", -10)
    refused("FIX -1 FSQRT", -24)


def calendars():
    # Meeus, Astronomical Algorithms, chapter 7
    for d, m, y, hours, want in [
            (1, 1, 2000, 12, "2451545.0"), (1, 1, 1999, 0, "2451179.5"),
            (27, 1, 1987, 0, "2446822.5"), (19, 6, 1987, 12, "2446966.0"),
            (27, 1, 1988, 0, "2447187.5"), (1, 1, 1900, 0, "2415020.5"),
            (1, 1, 1600, 0, "2305447.5"), (31, 12, 1600, 0, "2305812.5"),
            (10, 4, 837, 7.2, "2026871.8"), (31, 12, -123, 0, "1676496.5"),
            (1, 1, -122, 0, "1676497.5"), (12, 7, -1000, 12, "1356001.0"),
            (29, 2, -1000, 0, "1355866.5"), (17, 8, -1001, 21.6, "1355671.4"),
            (1, 1, -4712, 12, "0.0"), (4, 10, 1957, 19.44, "2436116.31"),
            (27, 1, 333, 12, "1842713.0"), (15, 10, 1582, 0, "2299160.5"),
            (4, 10, 1582, 0, "2299159.5"), (17, 11, 1858, 0, "2400000.5")]:
        ms = round(hours * 3600000)
        t = (ms % 1000, ms // 1000 % 60, ms // 60000 % 60, ms // 3600000, d, m, y)
        x = jd("%d %d %d %d %d %d %d DATE>JD" % t)
        check("JD of %s" % (t,), x, F(want), F(1, 1 << 32))
        check("the date of JD %s" % want, tuple(do("JD %s JD>DATE" % want)), t)
    day = datetime.date(1583, 1, 1)
    while day.year < 2600:
        n = day.toordinal() + 1721425
        check("JDN", do("%d %d %d DATE>JDN" % (day.day, day.month, day.year)), [n])
        check("the date of JDN", do("%d JDN>DATE" % n), [day.day, day.month, day.year])
        check("the day of the week", do("%d WEEKDAY" % n), [day.isoweekday()])
        check("the day of the year", do("%d %d %d DAY-OF-YEAR" % (day.day, day.month, day.year)),
              [day.timetuple().tm_yday])
        day += datetime.timedelta(random.randrange(1, 60))
    prev = None
    for n in list(range(-3000, 3000)) + list(range(2298800, 2299700)):
        d, m, y = do("%d JDN>DATE" % n)
        check("there and back", do("%d %d %d DATE>JDN" % (d, m, y)), [n])
        if prev and prev[0] == n - 1 and d != 1:
            check("the next day", d, 15 if n == 2299161 else prev[1] + 1)
        prev = n, d
    for _ in range(3000):               # both calendars, far away
        n = random.randrange(-5000000, 9000000)
        check("there and back", do("%d JDN>DATE DATE>JDN" % n), [n])
    for t, want in [("29 2 1900", 0), ("29 2 2000", -1), ("29 2 1500", -1), ("31 4 2027", 0),
                    ("10 10 1582", 0), ("0 1 2027", 0), ("1 13 2027", 0), ("31 12 2027", -1)]:
        check("%s DATE?" % t, do(t + " DATE?"), [want])
    check("1582", do("31 12 1582 DAY-OF-YEAR"), [355])


def set_clock():
    """2027-07-01 00:30:10.5"""
    f.set("DAYS", (datetime.date(2027, 7, 1) - datetime.date(2020, 1, 1)).days)
    f.set("CLOCK", 1810)
    f.set("CLOCK-JIFFY", 30)


def moments():
    for _ in range(3000):
        n, ms = random.randrange(-2000000, 5000000), random.randrange(86400000)
        x = jd("%d %d JDN>JD" % (ms, n))
        check("JDN>JD", x, n - F(1, 2) + F(ms, 86400000), F(1, 1 << 32))
        check("JD>JDN", do("%s JD>JDN" % put(x)), [ms, n])
    for s, want in [("2451545.25", "2451545.25000000"), ("-0.5", "-0.50000000"),
                    ("7", "7.00000000"), ("2460310.123456789", "2460310.12345679"),
                    ("1.999999999", "2.00000000")]:
        check("JD " + s, said("JD %s .JD" % s), want)
    for s in ("x", "12.3x", "1.2.3"):
        refused("JD " + s, -24)
    check(".JD-DATE", said("5 4 3 2 1 7 2027 DATE>JD .JD-DATE"), "2027-07-01 02:03:04.005")
    check(".JD-DATE", said("JD 1355866.5 .JD-DATE"), "-1000-02-29 00:00:00.000")
    check("MJD", said("JD 2451545 JD>MJD .JD"), "51544.50000000")
    check("MJD>JD", said("JD 51544.5 MJD>JD .JD"), "2451545.00000000")
    check("a midnight rounded up", said("JD 2451544.499999999 .JD-DATE"),
          "2000-01-01 00:00:00.000")
    set_clock()                         # in summer time
    check("UTC@", said("120 ZONE ! UTC@ .JD-DATE"), "2027-06-30 22:30:10.500")
    check("UTC>LOCAL", said("UTC@ UTC>LOCAL .JD-DATE"), "2027-07-01 00:30:10.500")
    check(".WEEKDAY", said("2 1 2027 DATE>JDN .WEEKDAY"), "Sa")
    do("0 ZONE !")


def delta_t(y):
    """Espenak and Meeus, in seconds: the originals."""
    def p(t, *c):
        return sum(k * t ** i for i, k in enumerate(c))
    if y < -500:
        return p((y - 1820) / 100, -20, 0, 32)
    if y < 500:
        return p(y / 100, 10583.6, -1014.41, 33.78311, -5.952053, -0.1798452, 0.022174192,
                 0.0090316521)
    if y < 1600:
        return p((y - 1000) / 100, 1574.2, -556.01, 71.23472, 0.319781, -0.8503463,
                 -0.005050998, 0.0083572073)
    if y < 1700:
        return p(y - 1600, 120, -0.9808, -0.01532, 1 / 7129)
    if y < 1800:
        return p(y - 1700, 8.83, 0.1603, -0.0059285, 0.00013336, -1 / 1174000)
    if y < 1860:
        return p(y - 1800, 13.72, -0.332447, 0.0068612, 0.0041116, -0.00037436, 0.0000121272,
                 -0.0000001699, 0.000000000875)
    if y < 1900:
        return p(y - 1860, 7.62, 0.5737, -0.251754, 0.01680668, -0.0004473624, 1 / 233174)
    if y < 1920:
        return p(y - 1900, -2.79, 1.494119, -0.0598939, 0.0061966, -0.000197)
    if y < 1941:
        return p(y - 1920, 21.20, 0.84493, -0.076100, 0.0020936)
    if y < 1961:
        return p(y - 1950, 29.07, 0.407, -1 / 233, 1 / 2547)
    return p(y - 1975, 45.45, 1.067, -1 / 260, -1 / 718)


def scales():
    ends = [-500, 500, 1600, 1700, 1800, 1860, 1900, 1920, 1941, 1961]
    for n in list(range(-3000000, 1538000, 20011)) + list(range(1538000, 2441300, 97)):
        y = 2000 + (n - 2451544.5) / 365.2425
        if min(abs(y - e) for e in ends) < 0.01:
            continue
        got = do("%d 0 SWAP TT-UTC" % n)[0] / 1000
        check("TT-UT in %.1f" % y, got, delta_t(y), 0.006 + abs(delta_t(y)) * 2e-6)
    for t, want in [("1 1 1972", 10), ("30 6 1972", 10), ("1 7 1972", 11), ("31 12 1979", 18),
                    ("1 1 1980", 19), ("1 1 2000", 32), ("31 12 2005", 32), ("1 1 2006", 33),
                    ("31 12 2016", 36), ("1 1 2017", 37), ("2 1 2027", 37), ("1 1 1960", 10)]:
        check("TAI-UTC " + t, do("0 %s DATE>JDN JDN>JD TAI-UTC" % t), [want])
    check("TT", said("0 0 0 12 1 1 2000 DATE>JD UTC>TT .JD-DATE"), "2000-01-01 12:01:04.184")
    check("TAI", said("0 0 0 0 1 1 2027 DATE>JD UTC>TAI .JD-DATE"), "2027-01-01 00:00:37.000")
    for _ in range(2000):
        x = F(random.randrange(0, 2500000 << 32), 1 << 32)
        check("TT>UTC", jd("%s UTC>TT TT>UTC" % put(x)), x, F(3, 86400000) + F(1, 1 << 30))
    for d in range(-120, 120):          # around a leap second
        x = F("2457754.5") + F(d, 86400)
        check("TT>UTC", jd("%s UTC>TT TT>UTC" % put(x)), x, F(4, 1 << 32))


def gmst(x, tt):
    """IAU 2006, in turns."""
    d, t = x - 2451545, (tt - 2451545) / 36525
    return (F("0.7790572732640") + d * F("1.00273781191135448") + (
        F("0.014506") + F("4612.156534") * t + F("1.3915817") * t ** 2
        - F("0.00000044") * t ** 3 - F("0.000029956") * t ** 4) / 1296000) % 1


def sidereal():
    for _ in range(3000):
        x = F(random.randrange(600000 << 32, 3200000 << 32), 1 << 32)
        tt = x + F(do("%s TT-UTC" % put(x))[0], 86400000)
        check("GMST at %.5f" % x, turns(turn("%s GMST" % put(x)) - gmst(x, tt)), 0, F(8, 1 << 32))
    for i in range(-64, 65):
        a = i * (1 << 25) + 12345
        check("SINE", do("%d SINE" % s32(a))[0] / 2 ** 30, math.sin(a / 2 ** 31 * math.pi), 2e-7)
    # the IAU's library SOFA, the values of its own test program (t_sofa_c.c), in radians
    for w, mjd, want, tol in [("ERA", 54388, 0.4022837240028158102, 3e-9),
                              ("GMST", 53736, 1.754174971870091203, 3e-9),
                              ("GAST", 53736, 1.754166137675019159, 3e-7)]:
        check("SOFA, " + w, float(turn("JD %d.5 %s" % (2400000 + mjd, w))) * 2 * math.pi, want, tol)
    # Meeus reckons with the IAU 1982, which is 0.0033 s less in 1987 (its precession)
    # Meeus, example 12.a: 1987 April 10, 0h UT: 13h 10m 46.3668s, apparent 46.1351s
    day = "0 0 0 0 10 4 1987 DATE>JD "
    sec = lambda h, m, s: F(h * 3600 + m * 60) + F(s)
    check("Meeus 12.a, mean", turn(day + "GMST") * 86400, sec(13, 10, "46.3701"), 0.0005)
    check("Meeus 12.a, apparent", turn(day + "GAST") * 86400, sec(13, 10, "46.1384"), 0.005)
    check("Meeus 12.b", turn("0 0 21 19 10 4 1987 DATE>JD GMST") * 86400,
          sec(8, 34, "57.0929"), 0.0005)
    do("0 0 24 7 DMS>TURN LONGITUDE ! 50 DUT1 !")
    check("LST", said("JD 2461407.5 2DUP LST LONGITUDE @ - .HMS"),
          said("JD 2461407.5 50 MS+ GAST .HMS"))
    for _ in range(300):
        x = F(random.randrange(2440000 << 32, 2470000 << 32), 1 << 32)
        a = random.randrange(1 << 32)
        y = jd("%d %s LST>JD" % (s32(a), put(x)))
        check("LST>JD", turns(turn("%s LST" % put(y)) - F(a, 1 << 32)) * 86400, 0, 0.0001)
        check("LST>JD: the next", 0 <= y - x < 1, True)
    do("0 LONGITUDE ! 0 DUT1 !")


def angles():
    check(".DMS", said("0 0 24 7 DMS>TURN .DMS"), "007:24:00.000")
    check(".DMS", said("500 7 30 122 DMS>TURN NEGATE .DMS"), "-122:30:07.500")
    check(".HMS", said("250 9 45 6 HMS>TURN .HMS"), "06:45:09.250")
    check("the place", said("0 30 51 33 DMS>TURN NEGATE LATITUDE ! 0 0 12 70 DMS>TURN NEGATE "
                            "LONGITUDE ! -430 HEIGHT ! .ASTRO").split("place ")[1],
          "-033:51:30.000 N  -070:12:00.000 E  -430 m\n")
    check("TURN>HMS rounded up", do("-1 TURN>HMS"), [0, 0, 0, 0])
    check("TURN>DMS rounded up", do("-1 TURN>DMS"), [0, 0, 0, 0])
    for _ in range(500):
        t = [random.randrange(1000), random.randrange(60), random.randrange(60)]
        h, g = random.randrange(24), random.randrange(360)
        check("HMS", do("%d %d %d %d HMS>TURN TURN>HMS" % (*t, h)), t + [h])
        check("DMS", do("%d %d %d %d DMS>TURN TURN>DMS" % (*t, g)), t + [g])


def run(name):
    """A part in its own process: its text, how many checks, how many wrong."""
    random.seed(name)
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        globals()[name]()
        print("%-10s %6d checks, %s" % (name, checks, "%d WRONG" % fails if fails else "all right"))
    return out.getvalue(), fails


def places():
    # Meeus, example 13.b: Venus from Washington, 1987 April 10, 19h 21m UT; his azimuth is
    # from the south
    do("0 56 3 77 DMS>TURN NEGATE LONGITUDE ! 0 17 55 38 DMS>TURN LATITUDE ! 0 PRESSURE !")
    alt, az = do("641 16 9 23 HMS>TURN 610 11 43 6 DMS>TURN NEGATE "
                 "0 0 21 19 10 4 1987 DATE>JD ALTAZ")
    check("Meeus 13.b, altitude", alt / 2 ** 32 * 360, 15.1249, 0.0001)
    check("Meeus 13.b, azimuth", (az & M32) / 2 ** 32 * 360, 68.0337 + 180, 0.0001)
    rad = 2 * math.pi / 2 ** 32
    worst = 0
    for i in range(6000):
        lat, dec = random.randrange(-1 << 30, (1 << 30) + 1), random.randrange(-1 << 30, (1 << 30) + 1)
        ha = random.randrange(-1 << 31, 1 << 31)
        if i % 50 == 0:                 # the corners
            lat, dec = random.choice([-1, 0, 1]) << 30, random.choice([-1, 0, 1]) << 30
        if i % 75 == 0:
            ha = s32(random.randrange(4) << 30)
        alt, az = do("%d %d %d ALSO ASTRO TILTED PREVIOUS" % (dec, ha, lat))
        p, t, h = lat * rad, dec * rad, ha * rad
        x, y, z = math.cos(t) * math.cos(h), math.cos(t) * math.sin(h), math.sin(t)
        want = [z * math.cos(p) - x * math.sin(p), -y, z * math.sin(p) + x * math.cos(p)]
        got = [math.cos(alt * rad) * math.cos(az * rad), math.cos(alt * rad) * math.sin(az * rad),
               math.sin(alt * rad)]
        worst = max(worst, math.dist(want, got))
    check("ALTAZ: at most so many arc seconds off", worst / math.pi * 648000, 0, 0.1)
    check(".ALTAZ", said("0 0 30 5 DMS>TURN NEGATE 0 0 15 270 DMS>TURN .ALTAZ"),
          "-005:30:00.000 270:15:00.000")


def air():
    """Refraction and parallax."""
    deg = lambda x: x / 2 ** 32 * 360
    alt = lambda x: s32(round(x / 360 * 2 ** 32))
    rad = math.radians
    # Meeus, chapter 16: Saemundsson's formula, 1010 hPa and 10 degrees, in minutes
    for i in range(1000):
        h, t = random.uniform(-1, 90), random.randrange(-30, 45)
        p, m = random.randrange(950, 1050), random.randrange(-430, 5000)
        want = 1.02 / math.tan(rad(h + 10.3 / (h + 5.11))) + 0.0019279
        want *= p * (1 - m / 44330.8) ** 5.25588 / 1010 * 283 / (273 + t)
        got = do("%d PRESSURE ! %d TEMPERATURE ! %d HEIGHT ! %d REFRACTION" % (p, t, m, alt(h)))
        check("the refraction at %.3f" % h, deg(got[0]) * 60, want, 0.0005 + abs(want) * 0.002)
    do("1010 PRESSURE ! 10 TEMPERATURE ! 0 HEIGHT !")
    check("at the horizon", deg(do("0 REFRACTION")[0]) * 60, 28.98, 0.01)
    check("at the zenith", do("$40000000 REFRACTION")[0], 0, 5)
    check("below the horizon", do("%d REFRACTION" % alt(-1.01)), [0])
    do("0 PRESSURE !")
    check("no air", do("0 REFRACTION"), [0])
    # Meeus, example 40.a: Mars from Palomar, 2003 August 28, 3h 17m; its place with the
    # parallax worked out by him, to 0.01 s and 0.1"
    do("0 50 51 116 DMS>TURN NEGATE LONGITUDE ! 0 22 21 33 DMS>TURN LATITUDE ! 1706 HEIGHT !")
    at = "0 0 17 3 28 8 2003 DATE>JD ALTAZ "
    near = do("592 23 0 0 DMS>TURN PARALLAX ! %d %d " % (
        alt(339.530208), alt(-15.771083)) + at + "0 PARALLAX !")
    far = do("540 8 38 22 HMS>TURN 0 30 46 15 DMS>TURN NEGATE " + at)
    for a, b, what in zip(near, far, ("altitude", "azimuth")):
        check("Meeus 40.a, " + what, deg(s32(a - b)) * 3600, 0, 0.25)
    # the moon, with vectors from the earth's middle (WGS 84)
    worst = 0
    for _ in range(2000):
        la, lst, m = random.uniform(-90, 90), random.uniform(0, 360), random.randrange(-430, 9000)
        dec, ha, hp = random.uniform(-90, 90), random.uniform(-180, 180), random.uniform(0.001, 1.03)
        e2, sl, cl = 0.00669437999, math.sin(rad(la)), math.cos(rad(la))
        n = 6378137 / math.sqrt(1 - e2 * sl * sl)
        place = (n + m) * cl, 0, (n * (1 - e2) + m) * sl        # x to the meridian
        d = 6378137 / math.sin(rad(hp))
        v = (d * math.cos(rad(dec)) * math.cos(rad(ha)) - place[0],
             -d * math.cos(rad(dec)) * math.sin(rad(ha)), d * math.sin(rad(dec)) - place[2])
        up, north, east = v[0] * cl + v[2] * sl, v[2] * cl - v[0] * sl, v[1]
        size = math.sqrt(up * up + north * north + east * east)
        a, z = do("%d LATITUDE ! %d HEIGHT ! %d PARALLAX ! %d %d %d ALSO ASTRO VECTOR NEARER "
                  "DIRECTION PREVIOUS" % (alt(la), m, alt(hp), alt(dec), alt(ha), alt(la)))
        a, z = rad(deg(a)), rad(deg(z))
        worst = max(worst, math.dist((east / size, north / size, up / size), (
            math.cos(a) * math.sin(z), math.cos(a) * math.cos(z), math.sin(a))))
    check("the moon: at most so many arc seconds off", math.degrees(worst) * 3600, 0, 0.15)
    # both in ALTAZ: the refraction is that of the altitude with the parallax
    do("%d LATITUDE ! 430 HEIGHT ! 0 LONGITUDE ! %d PARALLAX !" % (alt(47.2), alt(0.95)))
    for ra in range(0, 360, 15):
        a = do("%d %d JD 2461407.5 0 PRESSURE ! ALTAZ" % (alt(ra), alt(10)))
        b = do("%d %d JD 2461407.5 1013 PRESSURE ! ALTAZ" % (alt(ra), alt(10)))
        check("ALTAZ with both", b, [a[0] + do("%d REFRACTION" % a[0])[0], a[1]])


def precession():
    """IAU 2006, with matrices; Meeus reckons with that of 1976 (0.1 arc seconds)."""
    alt = lambda x: s32(round(x / 360 * 2 ** 32))
    deg = lambda x: (x & M32) / 2 ** 32 * 360
    # Meeus, example 21.b: theta Persei, 2028 November 13.19
    ra, dec = do("%d %d JD 2462088.69 J2000>DATE" % (alt(41.054063), alt(49.227750)))
    check("Meeus 21.b, ra", deg(ra), 41.547214, 0.00005)
    check("Meeus 21.b, dec", deg(dec), 49.348483, 0.00005)

    def turned(v, a, i):                # the axes turned by a about axis i
        j, k = (i + 1) % 3, (i + 2) % 3
        w = list(v)
        w[j] = math.cos(a) * v[j] + math.sin(a) * v[k]
        w[k] = math.cos(a) * v[k] - math.sin(a) * v[j]
        return w

    def vector(ra, dec):
        r = 2 * math.pi / 2 ** 32
        return [math.cos(dec * r) * math.cos(ra * r), math.cos(dec * r) * math.sin(ra * r),
                math.sin(dec * r)]
    worst = back = 0
    for i in range(3000):
        ra, dec = random.randrange(-1 << 31, 1 << 31), random.randrange(-1 << 30, (1 << 30) + 1)
        if i % 50 == 0:
            dec = random.choice([-1, 1]) << 30
        x = F(random.randrange(1700000 << 32, 3200000 << 32), 1 << 32)
        t = float((x - 2451545) / 36525)
        p = lambda *c: sum(k * t ** n for n, k in enumerate(c)) / 648000 * math.pi
        zeta = p(2.650545, 2306.083227, 0.2988499, 0.01801828, -0.000005971)
        z = p(-2.650545, 2306.077181, 1.0927348, 0.01826837, -0.000028596)
        theta = p(0, 2004.191903, -0.4294934, -0.04182264, -0.000007089)
        want = turned(turned(turned(vector(ra, dec), -zeta, 2), theta, 1), -z, 2)
        ra2, dec2 = do("%d %d %s J2000>DATE" % (ra, dec, put(x)))
        worst = max(worst, math.dist(want, vector(ra2, dec2)))
        ra3, dec3 = do("%d %d %s DATE>J2000" % (ra2, dec2, put(x)))
        back = max(back, math.dist(vector(ra, dec), vector(ra3, dec3)))
    check("J2000>DATE: at most so many arc seconds off", worst / math.pi * 648000, 0, 0.1)
    check("there and back", back / math.pi * 648000, 0, 0.15)


def main():
    parts = ["fixed", "calendars", "moments", "scales", "sidereal", "angles", "places", "air", "precession"]
    with multiprocessing.Pool(min(len(parts), max(1, (os.cpu_count() or 2) // 2)),
                              maxtasksperchild=1) as pool:
        wrong = 0
        for text, n in pool.imap(run, parts, chunksize=1):
            sys.stdout.write(text)
            sys.stdout.flush()
            wrong += n
    set_clock()
    print(said("60 ZONE ! 0 0 24 7 DMS>TURN LONGITUDE ! 0 0 12 47 DMS>TURN LATITUDE ! "
               "430 HEIGHT ! .ASTRO"))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
