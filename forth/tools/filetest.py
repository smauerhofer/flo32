#!/usr/bin/env python3
"""filetest.py: the file system (source/file.fb) tested on the PC, on a card that is only
in the PC's memory. Nothing here knows the board or a drive.

  python tools/filetest.py            (or make test-files)

A small FORTH in Python runs the text of source/file.fb, from its first block to RMTREE,
and CLEAN. The card can be made to have blocks that are damaged or unreadable, to refuse
writes, to lose the power in the middle of any write; Ctrl-C can come at any step. What
must hold after each of them: the files that are there are whole, and a change is done or
not done, never half.
"""
import argparse
import gc
import multiprocessing
import os
import re
import sys
import zlib

SRC = os.environ.get("FILETEST_SRC") or os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "source", "file.fb")
M32 = 0xFFFFFFFF


def s32(x):
    x &= M32
    return x - (1 << 32) if x & 0x80000000 else x


class Throw(Exception):
    def __init__(self, n):
        super().__init__("THROW %d" % n)
        self.n = n


class PowerOff(Exception):
    pass


class Card:
    """Sectors of 512 bytes; one never written is 0."""
    def __init__(self, blocks):
        self.sectors = blocks * 8
        self.data = {}
        self.unreadable = set()         # sectors
        self.refuse = lambda lba: False
        self.cut = None                 # the power goes off before this many sectors more
        self.gone = False               # no card
        self.writes = 0

    def read(self, lba, n):
        out = []
        for s in range(lba, lba + n):
            if self.gone or s in self.unreadable or not 0 <= s < self.sectors:
                return None
            out.append(self.data.get(s, bytes(512)))
        return b"".join(out)

    def write(self, lba, data):
        for i in range(0, len(data), 512):
            s = lba + i // 512
            if self.gone or self.refuse(s) or not 0 <= s < self.sectors:
                return False
            if self.cut is not None:
                if self.cut == 0:
                    raise PowerOff()
                self.cut -= 1
            self.data[s] = bytes(data[i:i + 512])
            self.unreadable.discard(s)
            self.writes += 1
        return True

    def copy(self):
        c = Card(0)
        c.sectors = self.sectors
        c.data = dict(self.data)
        c.unreadable = set(self.unreadable)
        return c


def blocks_of(path):
    """The source blocks: (title, text lines without the comment-only tail)."""
    out = []
    for line in open(path, encoding="utf-8").read().split("\n"):
        m = re.match(r'@(block|shadow)(?: title="([^"]*)")?', line)
        if m:
            out.append((m.group(1), m.group(2), []))
        elif out:
            out[-1][2].append(line)
    return [(t, "\n".join(ls)) for k, t, ls in out if k == "block"]


class Forth:
    SIZE = 24 << 20

    def __init__(self, card):
        self.card = card
        self.m = bytearray(self.SIZE)
        self.here = 4096
        self.heap = 4 << 20             # ALLOCATE: first fit, for the tests
        self.used = {}
        self.ds, self.rs = [], []
        self.w = {}
        self.xts = []                   # an xt: its place here
        self.cur = None                 # the word being compiled
        self.state = False
        self.out = []
        self.nobrk = 0
        self.steps = 0
        self.brk_at = None              # Ctrl-C at this step
        self.brk_wait = False
        self.now = 220000000
        self.src, self.pos = "", 0
        self.tib = self.allot(65536)
        self.bufs = {}                  # block: address
        self.bufat = [self.allot(4096) for _ in range(4)]
        self.bufno = [None] * 4
        self.dirty = [False] * 4
        self.nextbuf = self.lastbuf = 0
        self.prims()

    # ---- memory
    def allot(self, n):
        a = self.here
        self.here = (a + n + 3) & ~3
        return a

    def at(self, a):
        if a & 3 or not 0 < a < self.SIZE:
            raise Throw(-23)
        return int.from_bytes(self.m[a:a + 4], "little", signed=True)

    def put(self, a, x):
        if a & 3 or not 0 < a < self.SIZE:
            raise Throw(-23)
        self.m[a:a + 4] = (x & M32).to_bytes(4, "little")

    def room(self, a, n):
        if n < 0 or not 0 < a <= self.SIZE - n:
            raise Throw(-9)

    def get(self, a, n):
        self.room(a, n)
        return bytes(self.m[a:a + n])

    def allocate(self, n):
        n = max(n + 15 & ~15, 16)
        a = self.heap
        for b in sorted(self.used):
            if b - a >= n:
                break
            a = b + self.used[b]
        if a + n > self.SIZE:
            return 0, -59
        self.used[a] = n
        self.m[a:a + n] = b"\xA5" * n
        return a, 0

    def free(self, a):
        return 0 if self.used.pop(a, None) else -60

    # ---- the words in Python
    def prims(self):
        ds, rs = self.ds, self.rs
        pop, push = ds.pop, lambda x: ds.append(s32(x))
        w = self.w

        def d(name, f):
            w[name] = ("p", f)

        def two(name, f):
            def g():
                b = pop()
                a = pop()
                push(f(a, b))
            d(name, g)

        def one(name, f):
            d(name, lambda: push(f(pop())))
        fl = lambda x: -1 if x else 0
        u = lambda x: x & M32
        two("+", lambda a, b: a + b); two("-", lambda a, b: a - b)
        two("*", lambda a, b: a * b); two("/", lambda a, b: a // b)
        two("MOD", lambda a, b: a % b)
        two("AND", lambda a, b: a & b); two("OR", lambda a, b: a | b)
        two("XOR", lambda a, b: a ^ b)
        two("LSHIFT", lambda a, b: u(a) << b); two("RSHIFT", lambda a, b: u(a) >> b)
        two("=", lambda a, b: fl(a == b)); two("<>", lambda a, b: fl(a != b))
        two("<", lambda a, b: fl(a < b)); two(">", lambda a, b: fl(a > b))
        two("U<", lambda a, b: fl(u(a) < u(b))); two("U>", lambda a, b: fl(u(a) > u(b)))
        two("MIN", min); two("MAX", max)
        one("0=", lambda a: fl(a == 0)); one("0<", lambda a: fl(a < 0))
        one("0>", lambda a: fl(a > 0)); one("0<>", lambda a: fl(a != 0))
        one("1+", lambda a: a + 1); one("1-", lambda a: a - 1)
        one("2*", lambda a: a * 2); one("2/", lambda a: a >> 1)
        one("CELLS", lambda a: a * 4); one("CELL+", lambda a: a + 4)
        one("NEGATE", lambda a: -a); one("INVERT", lambda a: ~a)

        def within():
            hi, lo, x = pop(), pop(), pop()
            push(fl(u(x - lo) < u(hi - lo)))
        d("WITHIN", within)

        def pick():
            n = pop()
            if n < 0 or n >= len(ds):
                raise Throw(-4)
            push(ds[-1 - n])
        d("PICK", pick)

        def need(n):
            if len(ds) < n:
                raise Throw(-4)

        def st(name, n, f):
            def g():
                need(n)
                a = ds[-n:]
                del ds[-n:]
                ds.extend(f(*a))
            d(name, g)
        st("DUP", 1, lambda a: (a, a)); st("DROP", 1, lambda a: ())
        st("SWAP", 2, lambda a, b: (b, a)); st("OVER", 2, lambda a, b: (a, b, a))
        st("ROT", 3, lambda a, b, c: (b, c, a)); st("-ROT", 3, lambda a, b, c: (c, a, b))
        st("NIP", 2, lambda a, b: (b,)); st("TUCK", 2, lambda a, b: (b, a, b))
        st("2DUP", 2, lambda a, b: (a, b, a, b)); st("2DROP", 2, lambda a, b: ())
        st("2SWAP", 4, lambda a, b, c, e: (c, e, a, b))
        st("2OVER", 4, lambda a, b, c, e: (a, b, c, e, a, b))
        st("?DUP", 1, lambda a: (a, a) if a else (a,))
        st("COUNT", 1, lambda a: (a + 1, self.m[a])); st("/STRING", 3, lambda a, n, k: (a + k, n - k))
        d(">R", lambda: rs.append(pop())); d("R>", lambda: ds.append(rs.pop()))
        d("R@", lambda: ds.append(rs[-1])); d("I", lambda: ds.append(rs[-1]))
        d("J", lambda: ds.append(rs[-3]))

        def two_to_r():
            b, a = pop(), pop()
            rs.extend((a, b))
        d("2>R", two_to_r)

        def two_from_r():
            b, a = rs.pop(), rs.pop()
            ds.extend((a, b))
        d("2R>", two_from_r)
        d("UNLOOP", lambda: rs.__delitem__(slice(-2, None)))
        d("@", lambda: push(self.at(pop())))
        d("!", lambda: self.put(pop(), pop()))

        def plus_store():
            a = pop()
            self.put(a, self.at(a) + pop())
        d("+!", plus_store)

        def cfetch():
            a = pop()
            self.room(a, 1)
            push(self.m[a])
        d("C@", cfetch)

        def cstore():
            a, c = pop(), pop()
            self.room(a, 1)
            self.m[a] = c & 255
        d("C!", cstore)

        def seek_c():
            a, end, c1, c2 = ds[-4:]
            del ds[-4:]
            while a < end and self.m[a] not in (c1, c2):
                a += 1
            ds.append(a)
        d("SEEK-C", seek_c)

        def fill():
            c, n, a = pop(), pop(), pop()
            if n > 0:
                self.room(a, n)
                self.m[a:a + n] = bytes([c & 255]) * n
        d("FILL", fill)

        def move():
            n, b, a = pop(), pop(), pop()
            if n > 0:
                self.room(a, n)
                self.room(b, n)
                self.m[b:b + n] = self.m[a:a + n]
        d("MOVE", move)

        def allocate():
            a, e = self.allocate(pop())
            ds.extend((a, e))
        d("ALLOCATE", allocate)
        d("FREE", lambda: push(self.free(pop())))

        def resize():
            n, a = pop(), pop()
            b, e = self.allocate(n)
            if e:
                ds.extend((a, e))
                return
            k = min(n, self.used[a])
            self.m[b:b + k] = self.m[a:a + k]
            self.free(a)
            ds.extend((b, 0))
        d("RESIZE", resize)

        def crc32():
            n, a = pop(), pop()
            push(zlib.crc32(self.get(a, n)))
        d("CRC32", crc32)

        def throw():
            n = pop()
            if n:
                raise Throw(n)
        d("THROW", throw)

        def catch():
            xt = pop()
            depth, rdepth = len(ds), len(rs)
            try:
                self.run(xt)
            except Throw as e:
                del ds[depth:]
                while len(ds) < depth:
                    ds.append(0)
                del rs[rdepth:]
                push(e.n)
            else:
                push(0)
        d("CATCH", catch)
        d("EXECUTE", lambda: self.run(pop()))

        def sd(write):
            n, lba, a = pop(), pop(), pop()
            self.nobrk += 1
            if write:
                ok = self.card.write(lba, self.get(a, n * 512))
            else:
                b = self.card.read(lba, n)
                ok = b is not None
                if ok:
                    self.room(a, len(b))
                    self.m[a:a + len(b)] = b
            push(0 if ok else 1)
            self.break_on()
        d("SD-READS", lambda: sd(False)); d("SD-WRITES", lambda: sd(True))

        def erase():
            n, lba = pop(), pop()
            for s in [s for s in self.card.data if lba <= s < lba + n]:
                del self.card.data[s]
            push(0)
        d("SD-ERASE", erase)

        def off():
            self.nobrk += 1
        d("BREAK-OFF", off); d("BREAK-ON", self.break_on)
        d("NOW", lambda: push(self.now)); d("MILLIS", lambda: push(self.var("MILLIS")))
        d("BLOCK", lambda: push(self.block(pop())))

        def update():
            self.dirty[self.lastbuf] = True
        d("UPDATE", update); d("SAVE-BUFFERS", self.save_buffers)
        d("TYPE", lambda: self.out.append(self.get(*reversed((pop(), pop()))).decode("latin-1")))
        d("CR", lambda: self.out.append("\n")); d("EMIT", lambda: self.out.append(chr(pop())))
        d("SPACES", lambda: self.out.append(" " * max(pop(), 0))); d("SPACE", lambda: self.out.append(" "))
        d("U.", lambda: self.out.append("%d " % u(pop()))); d(".", lambda: self.out.append("%d " % pop()))
        d("EVALUATE", lambda: self.evaluate(self.get(*reversed((pop(), pop()))).decode("latin-1")))

        def parse_name():
            t = self.word()
            b = t.encode("latin-1")
            a = self.tib + 32768
            self.m[a:a + len(b)] = b
            ds.extend((a, len(b)))
        d("PARSE-NAME", parse_name)

        def rng():
            name = self.word()
            b = self.block(0)
            for i in range(64, 4096, 16):
                n = self.get(b + i, 8)
                if n[0] == 0:
                    raise Throw(-260)
                if n.decode().strip() == name:
                    ds.extend((self.at(b + i + 8), self.at(b + i + 12)))
                    return
        d("RANGE", rng)
        d("HERE", lambda: push(self.here))

        def allot():
            self.here += pop()
        d("ALLOT", allot)

        def comma():
            self.put(self.here, pop())
            self.here += 4
        d(",", comma)

        def ccomma():
            self.m[self.here] = pop() & 255
            self.here += 1
        d("C,", ccomma)

        def align():
            self.here = self.here + 3 & ~3
        d("ALIGN", align)
        for n in "ALSO PREVIOUS DEFINITIONS ONLY FORTH DECIMAL".split():
            d(n, lambda: None)
        d("FORTH-WORDLIST", lambda: push(0)); d("SET-CURRENT", pop)
        w["BL"] = ("c", 32); w["TRUE"] = ("c", -1); w["FALSE"] = ("c", 0)
        w["BASE"] = ("c", self.allot(4))
        w["MILLIS"] = ("c", self.allot(4))

        def vocabulary():
            self.w[self.word()] = ("p", lambda: None)
        d("VOCABULARY", vocabulary)

        def create():
            self.here = self.here + 3 & ~3
            self.w[self.word()] = ("c", self.here)
        d("CREATE", create)

        def variable():
            self.w[self.word()] = ("c", self.allot(4))
        d("VARIABLE", variable)

        def constant():
            self.w[self.word()] = ("c", pop())
        d("CONSTANT", constant)

    def var(self, name):
        return self.w[name][1]

    def value(self, name):
        return self.at(self.var(name))

    def set(self, name, x):
        self.put(self.var(name), x)

    def break_on(self):
        self.nobrk -= 1
        if self.nobrk == 0 and self.brk_wait:
            self.brk_wait = False
            raise Throw(-28)

    def block(self, n):
        if n in self.bufno:
            self.lastbuf = self.bufno.index(n)
        else:
            i = self.nextbuf
            self.nextbuf = (i + 1) % 4
            self.flush(i)
            b = self.card.read(n * 8, 8)
            if b is None:
                self.bufno[i] = None
                raise Throw(-33)
            a = self.bufat[i]
            self.m[a:a + 4096] = b
            self.bufno[i], self.lastbuf = n, i
        return self.bufat[self.lastbuf]

    def flush(self, i):
        if self.dirty[i]:
            if not self.card.write(self.bufno[i] * 8, self.get(self.bufat[i], 4096)):
                raise Throw(-34)
            self.dirty[i] = False

    def save_buffers(self):
        for i in range(4):
            self.flush(i)

    # ---- running
    def run(self, xt):
        kind, x = self.xts[xt]
        self.call(kind, x)

    def call(self, kind, x):
        if kind == "p":
            try:
                x()
            except IndexError:
                raise Throw(-4)
            return
        if kind == "c":
            self.ds.append(x)
            return
        code, ds, rs, ip = x, self.ds, self.rs, 0
        while ip < len(code):
            op, arg = code[ip]
            ip += 1
            self.steps += 1
            if self.steps == self.brk_at:
                self.brk_wait = True
            if self.brk_wait and not self.nobrk:
                self.brk_wait = False
                raise Throw(-28)
            if op == "w":
                self.call(*arg)
            elif op == "l":
                ds.append(arg)
            elif op == "0b":
                if not ds:
                    raise Throw(-4)
                if ds.pop() == 0:
                    ip = arg
            elif op == "b":
                ip = arg
            elif op == "do":
                i, lim = ds.pop(), ds.pop()
                if arg is not None and i == lim:
                    ip = arg
                else:
                    rs.extend((lim, i))
            elif op in ("loop", "+loop"):
                step = 1 if op == "loop" else ds.pop()
                i, lim = rs[-1], rs[-2]
                rs[-1] = s32(i + step)
                crossed = rs[-1] == lim if step == 1 else \
                    (s32(i - lim) < 0) != (s32(i - lim) + step < 0)
                if crossed:
                    del rs[-2:]
                else:
                    ip = arg
            elif op == "leave":
                del rs[-2:]
                ip = arg
            elif op == "exit":
                return

    # ---- the text
    def word(self):
        s, n = self.src, len(self.src)
        while self.pos < n and s[self.pos] <= " ":
            self.pos += 1
        a = self.pos
        while self.pos < n and s[self.pos] > " ":
            self.pos += 1
        t = s[a:self.pos]
        self.pos += 1
        return t

    def until(self, c):
        i = self.src.index(c, self.pos)
        t = self.src[self.pos:i]
        self.pos = i + 1
        return t

    def xt(self, name):
        e = self.w[name]
        self.xts.append(e)
        return len(self.xts) - 1

    def string(self, t):
        b = t.encode("latin-1")
        a = self.allot(len(b) + 1)
        self.m[a:a + len(b)] = b
        return a, len(b)

    def evaluate(self, text):
        old = self.src, self.pos
        self.src, self.pos = text, 0
        try:
            while True:
                t = self.word()
                if not t:
                    if self.pos > len(self.src):
                        break
                    continue
                self.one(t)
        finally:
            self.src, self.pos = old

    def one(self, t):
        code = self.cur[1] if self.state else None
        cs = self.cs if self.state else None
        if t == "//":
            i = self.src.find("\n", self.pos - 1)
            self.pos = len(self.src) + 1 if i < 0 else i + 1
        elif t == "(":
            self.until(")")
        elif t == ":":
            self.cur = (self.word(), [])
            self.state, self.cs, self.leaves = True, [], []
        elif t in ("[DEFINED]", "[IF]", "\\S", "\\\\S", "[THEN]"):
            raise SystemExit("filetest: %s is not known here" % t)
        elif not self.state:
            if t == "S\"":
                self.ds.extend(self.string(self.until('"')))
            elif t == "'":
                self.ds.append(self.xt(self.word()))
            elif t == "[CHAR]" or t == "CHAR":
                self.ds.append(ord(self.word()[0]))
            elif t in self.w:
                self.call(*self.w[t])
            else:
                self.ds.append(self.number(t))
        elif t == ";":
            if cs:
                raise SystemExit("filetest: %s: not closed" % self.cur[0])
            self.w[self.cur[0]] = ("f", code)
            self.state = False
        elif t == "S\"" or t == ".\"":
            a, n = self.string(self.until('"'))
            code += [("l", a), ("l", n)]
            if t == ".\"":
                code.append(("w", self.w["TYPE"]))
        elif t == "[']":
            code.append(("l", self.xt(self.word())))
        elif t == "[CHAR]":
            code.append(("l", ord(self.word()[0])))
        elif t == "RECURSE":
            code.append(("w", ("f", code)))
        elif t == "EXIT":
            code.append(("exit", 0))
        elif t == "IF" or t == "WHILE":
            code.append(("0b", None))
            e = ("if", len(code) - 1)
            if t == "WHILE":
                cs.insert(-1, e)
            else:
                cs.append(e)
        elif t == "ELSE":
            code.append(("b", None))
            k, i = cs.pop()
            code[i] = (code[i][0], len(code))
            cs.append(("if", len(code) - 1))
        elif t == "THEN":
            k, i = cs.pop()
            assert k == "if", self.cur[0]
            code[i] = (code[i][0], len(code))
        elif t == "BEGIN":
            cs.append(("begin", len(code)))
        elif t in ("AGAIN", "UNTIL", "REPEAT"):
            k, i = cs.pop()
            assert k == "begin", self.cur[0]
            code.append(("0b" if t == "UNTIL" else "b", i))
            if t == "REPEAT":
                k, j = cs.pop()
                code[j] = (code[j][0], len(code))
        elif t in ("DO", "?DO"):
            code.append(("do", None))
            cs.append(("do", len(code)))
            self.leaves.append([len(code) - 1] if t == "?DO" else [])
        elif t == "LEAVE":
            code.append(("leave", None))
            self.leaves[-1].append(len(code) - 1)
        elif t in ("LOOP", "+LOOP"):
            k, i = cs.pop()
            assert k == "do", self.cur[0]
            code.append((t.lower(), i))
            for j in self.leaves.pop():
                code[j] = (code[j][0], len(code))
        elif t in self.w:
            code.append(("w", self.w[t]))
        else:
            code.append(("l", self.number(t)))

    def number(self, t):
        try:
            return s32(int(t[1:], 16) if t[0] == "$" else int(t))
        except ValueError:
            raise SystemExit("filetest: %s ? (in %s)" % (t, self.cur and self.cur[0]))


BLOCKS = 3 << 20                        # a card of 12 GB
LOG_ID_AT = 48


def new_card():
    """As NEW-VOLUME lays it out."""
    c = Card(BLOCKS)
    b = bytearray(4096)
    b[0:8] = (0x900DCA4D).to_bytes(4, "little") + (2).to_bytes(4, "little")
    b[16:20] = b"test"
    rest = BLOCKS - 1048576
    d = (rest // 16 + 1023) & ~1023
    for i, (n, a, k) in enumerate((("BOOT", 1, 255), ("FONTS", 256, 256), ("SYSTEM", 512, 512),
                                   ("SOURCE", 1024, 1047552), ("DIR", 1048576, d),
                                   ("DATA", 1048576 + d, rest - d))):
        at = 64 + 16 * i
        b[at:at + 16] = n.ljust(8).encode() + a.to_bytes(4, "little") + k.to_bytes(4, "little")
    c.write(0, bytes(b))
    return c


TEXT = None


def text_of_file_fb():
    blocks = blocks_of(SRC)
    out = []
    for title, t in blocks:
        out.append(re.sub(r"^\[DEFINED\] FILE .*$", "", t, flags=re.M))
        if title == "FILE: RMTREE":
            break
    out += [t for title, t in blocks if title == "FILE: longer, shorter, appended"]
    rest = "\n".join(t for _, t in blocks)
    for name in ("FREE-BLKS", "CLEAN", "DF"):
        at = -1 if name == "FREE-BLKS" else len(out)        # RESIZE-FILE needs it
        out.insert(at, re.search(r"^: %s \(.*?;$" % re.escape(name), rest, re.M | re.S).group(0))
    # SEEK-C is flo32 code: here it is one of Forth's own words
    return re.sub(r"^CODE .*?^END-CODE", "", "\n".join(out), flags=re.M | re.S)


class Fs:
    """The board started with this card: the file system loaded, and words for the tests."""
    def __init__(self, card):
        global TEXT
        TEXT = TEXT or text_of_file_fb()
        gc.collect()                    # the one before: 24 MB
        self.card = card
        self.f = Forth(card)
        self.f.evaluate(TEXT)

    def do(self, line):
        f = self.f
        del f.ds[:], f.rs[:], f.out[:]
        f.nobrk, f.brk_wait = 0, False
        try:
            f.evaluate(line)
        except Throw as e:
            return e.n
        return 0

    def save(self, name, data):
        f = self.f
        a, e = f.allocate(len(data))
        assert not e
        f.m[a:a + len(data)] = data
        try:
            return self.do("%d %d SAVE-FILE %s" % (a, len(data), name))
        finally:
            f.free(a)

    def change(self, name, at, data):
        """Bytes written into a file that is there: its first ior."""
        f = self.f
        a, n = f.string(data.decode("latin-1"))
        if "CHG" not in f.w:
            f.evaluate(""": CHG ( a n pos p pn -- ior )
                R/W OPEN-FILE ?DUP IF NIP NIP NIP NIP EXIT THEN >R
                0 R@ REPOSITION-FILE DUP 0= IF DROP R@ WRITE-FILE ELSE NIP NIP THEN
                R> CLOSE-FILE OVER IF DROP ELSE NIP THEN ;""")
        r = self.do('%d %d %d S" %s" CHG' % (a, n, at, name))
        return r or f.ds[-1]

    def words(self):
        """APP appends, RSZ changes the length, RUNS counts a file's pieces."""
        if "APP" not in self.f.w:
            self.f.evaluate(""": APP ( a n p pn -- ior )
                APPEND-FILE ?DUP IF NIP NIP NIP EXIT THEN >R
                R@ WRITE-FILE ?DUP IF R> ABANDON EXIT THEN  R> CLOSE-FILE ;
              : RSZ ( n p pn -- ior )
                R/W OPEN-FILE ?DUP IF NIP NIP EXIT THEN >R
                0 R@ RESIZE-FILE  R> CLOSE-FILE OVER IF DROP ELSE NIP THEN ;
              : RUNS ( a n -- n ) FIND E E-MORE @ 1+ ;""")

    def append(self, name, data):
        self.words()
        f = self.f
        a, e = f.allocate(max(1, len(data)))
        assert not e
        f.m[a:a + len(data)] = data
        r = self.do('%d %d S" %s" APP' % (a, len(data), name))
        r = r or f.ds[-1]
        f.free(a)
        return r

    def resize(self, name, n):
        self.words()
        return self.do('%d S" %s" RSZ' % (n, name)) or self.f.ds[-1]

    def runs(self, name):
        self.words()
        assert self.do('S" %s" RUNS' % name) == 0
        return self.f.ds[-1]

    def tree(self):
        """{path: None for a directory, else the bytes}; an ior when it cannot be read."""
        r = self.do("MOUNT")
        if r:
            return r
        f = self.f
        rows = {}
        for row in range(1, f.value("FS-ROWS")):
            e = f.value("FS-TAB") + row * 128
            if f.m[e + 27] == 1:
                rows[row] = e
        names = {0: ""}

        def path(row):
            if row not in names:
                e = rows[row]
                names[row] = path(f.at(e + 4)) + "/" + f.get(e + 65, f.m[e + 64]).decode("latin-1")
            return names[row]
        out = {}
        for row, e in rows.items():
            if f.m[e + 24] == 255:
                continue
            p = path(row)
            assert p not in out, "twice: " + p
            if f.m[e + 24] == 3:
                out[p] = None
                continue
            r = self.do("LOAD-FILE %s" % p)
            if r:
                out[p] = r
                continue
            a, n = f.ds[-2:]
            out[p] = f.get(a, n)
            f.free(a)
        return out

    def v(self, name):
        return self.f.value(name)


# -------------------------------------------------------------------------- the tests
FAILS = 0
CHECKS = 0


def check(what, got, want):
    global FAILS, CHECKS
    CHECKS += 1
    if got != want:
        FAILS += 1
        if FAILS < 15:
            if isinstance(got, dict) and isinstance(want, dict):
                got = {k: (v if not isinstance(v, bytes) else len(v)) for k, v in got.items()
                       if want.get(k, 0) != v}
                want = {k: (v if not isinstance(v, bytes) else len(v)) for k, v in want.items()}
            print("FAIL: %s: %.300r, not %.300r" % (what, got, want))


def data(n, seed):
    return bytes((i * 7 + seed * 31 + (i >> 8)) & 255 for i in range(n))


def block_lba(fs, q):
    return (q % fs.v("LOG-N") + fs.v("LOG-LO")) * 8


def standard():
    """A card with a few files and directories, two checkpoints and changes behind them."""
    fs = Fs(new_card())
    want = {}
    for i in range(40):
        check("mkdir", fs.do('S" d%d" (MKDIR)' % i), 0)
        want["/d%d" % i] = None
    for i in range(6):
        b = data(3000 * i + 10, i)
        check("save", fs.save("d%d/f%d.txt" % (i, i), b), 0)
        want["/d%d/f%d.txt" % (i, i)] = b
    check("checkpoint", fs.do("CHECKPOINT"), 0)
    check("mkdir", fs.do('S" late" (MKDIR)'), 0)
    want["/late"] = None
    check("checkpoint", fs.do("CHECKPOINT"), 0)
    for i in range(3):
        b = data(500, 50 + i)
        check("save", fs.save("n%d.txt" % i, b), 0)
        want["/n%d.txt" % i] = b
    for n, size in (("log.txt", 300001), ("log2.txt", 290000)):     # only their end is copied
        b = data(size, len(n))
        check("save", fs.save(n, b), 0)
        want["/" + n] = b
    for i in range(2):                  # the first in two pieces
        b = data(5000, 90 + i)
        check("append", fs.append("log.txt", b), 0)
        want["/log.txt"] += b
    check("  in pieces", fs.runs("log.txt"), 2)
    check("the standard card", fs.tree(), want)
    return fs, want


def spoil(card, lba):
    card.data[lba + 3] = b"\x55" * 512


def test_log(fs0, want):
    seq, ck = fs0.v("LOG-SEQ"), fs0.v("LOG-CK")
    lba = lambda q: block_lba(fs0, q)
    ck_blocks = [q for q in range(ck, ck + 9)
                 if int.from_bytes(fs0.card.read(lba(q), 1)[12:16], "little") in (2, 3)
                 and q <= seq]
    print("  the log: blocks 0 .. %d, the last checkpoint %s" % (seq, ck_blocks))
    for how in ("damaged", "unreadable"):
        def hurt(c, q):
            if how == "damaged":
                spoil(c, lba(q))
            else:
                c.unreadable.add(lba(q) + 3)
        for q in ck_blocks:
            c = fs0.card.copy()
            hurt(c, q)
            fs = Fs(c)
            check("%s: checkpoint block %d" % (how, q), fs.tree(), want)
            check("  nothing lost", fs.v("FS-LOST"), 0)
            check("  the next change", fs.do('S" x" (MKDIR)'), 0)
            fs = Fs(c)
            check("  after it", fs.tree(), dict(want, **{"/x": None}))
            check("  healed", (fs.v("FS-BAD"), fs.v("FS-LOST")), (0, 0))
            check("  CLEAN", fs.do("CLEAN"), 0)
            check("  after CLEAN", Fs(c).tree(), dict(want, **{"/x": None}))
        # the whole checkpoint
        c = fs0.card.copy()
        for q in ck_blocks:
            hurt(c, q)
        fs = Fs(c)
        check("%s: the whole checkpoint" % how, fs.tree(), want)
        # a change: that one is missing, the others are there, CLEAN refuses
        for i, q in enumerate(range(seq - 6, seq - 4)):
            c = fs0.card.copy()
            hurt(c, q)
            fs = Fs(c)
            w = dict(want)
            del w["/n%d.txt" % i]
            check("%s: change %d" % (how, q), fs.tree(), w)
            check("  lost", fs.v("FS-LOST"), 1)
            check("  CLEAN refuses", fs.do("CLEAN"), -284)
            fs.do("DF")
            check("  DF says so", "changes were lost" in "".join(fs.f.out), True)
            check("  a change", fs.do('S" x" (MKDIR)'), 0)
            fs = Fs(c)
            w["/x"] = None
            check("  after it", fs.tree(), w)
            check("  still known", (fs.v("FS-BAD"), fs.v("FS-LOST")), (0, 1))
            check("  CLEAN refuses still", fs.do("CLEAN"), -284)
            check("  allowed", fs.do('0 FS-LOST ! CLEAN'), 0)
            check("  after CLEAN", Fs(c).tree(), w)
        # every single block of the log: never an error, never a file with wrong bytes
        for q in range(seq + 1):
            c = fs0.card.copy()
            hurt(c, q)
            t = Fs(c).tree()
            check("%s: block %d: mounted" % (how, q), isinstance(t, dict), True)
            if isinstance(t, dict):
                # a change that is lost: the file as it was before it
                old = [want["/log.txt"][:n] for n in (300001, 305001)]
                check("  nothing else", {k: v for k, v in t.items() if want.get(k, 0) != v
                                         and not (k == "/log.txt" and v in old)}, {})
    c = fs0.card.copy()
    fs = Fs(c)
    c.gone = True
    check("no card", fs.do("MOUNT"), -33)
    c.gone = False
    check("the card back", fs.tree(), want)


def change_list(fs):
    """The changes the power and Ctrl-C tests make: name, what it does, the state after."""
    big = data(40000, 9)
    new = data(7000, 77)

    def w(k, v=None, gone=()):
        return lambda t: {**{a: b for a, b in t.items() if a not in gone}, k: v}
    return [
        ("a new file", lambda s: s.save("new.txt", new), w("/new.txt", new)),
        ("a file replaced", lambda s: s.save("d5/f5.txt", big), w("/d5/f5.txt", big)),
        ("a file changed", lambda s: s.change("d4/f4.txt", 100, b"CHANGED"),
         lambda t: {**t, "/d4/f4.txt": t["/d4/f4.txt"][:100] + b"CHANGED" + t["/d4/f4.txt"][107:]}),
        ("a directory", lambda s: s.do('S" d1/sub" (MKDIR)'), w("/d1/sub")),
        ("renamed", lambda s: s.do('S" n0.txt" S" late/m.txt" (MV)'),
         lambda t: {**{a: b for a, b in t.items() if a != "/n0.txt"}, "/late/m.txt": t["/n0.txt"]}),
        ("deleted", lambda s: s.do('S" d2/f2.txt" (DEL)'),
         lambda t: {a: b for a, b in t.items() if a != "/d2/f2.txt"}),
        ("a checkpoint", lambda s: s.do("CHECKPOINT"), lambda t: t),
        ("appended", lambda s: s.append("log.txt", big),
         lambda t: {**t, "/log.txt": t["/log.txt"] + big}),
        ("the first time", lambda s: s.append("log2.txt", new),
         lambda t: {**t, "/log2.txt": t["/log2.txt"] + new}),
        ("made shorter", lambda s: s.resize("log.txt", 280000),
         lambda t: {**t, "/log.txt": t["/log.txt"][:280000]}),
        ("made longer", lambda s: s.resize("log2.txt", 350000),
         lambda t: {**t, "/log2.txt": t["/log2.txt"].ljust(350000, b"\0")}),
        ("RMTREE", lambda s: s.do('S" d3" FIND (RMTREE)'),
         lambda t: {a: b for a, b in t.items() if not (a + "/").startswith("/d3/")}),
    ]


def test_power(fs0, want, which):
    """The power off before every single sector a change writes."""
    for name, act, after in change_list(fs0)[which:which + 1]:
        c = fs0.card.copy()
        fs = Fs(c)
        fs.do("MOUNT")
        n0 = c.writes
        check(name, act(fs), 0)
        new = after(want)
        check("  done", fs.tree(), new)
        check("  on the card", Fs(c).tree(), new)
        n = c.writes - n0
        done = 0
        for k in range(n):
            c = fs0.card.copy()
            fs = Fs(c)
            fs.do("MOUNT")
            c.cut = k
            try:
                act(fs)
                check("the power was not cut", True, False)
            except PowerOff:
                pass
            c.cut = None
            t = Fs(c).tree()
            done += t == new
            check("power off, %s, sector %d: before or after" % (name, k), t == want or t == new, True)
        print("  power: %-16s %3d sectors, each time as before or as after" % (name, n))


def test_break(fs0, want, times, which):
    """Ctrl-C at so many steps of change `which`, spread over all it does."""
    for name, act, after in change_list(fs0)[which:which + 1]:
        c = fs0.card.copy()
        fs = Fs(c)
        fs.do("MOUNT")
        s0 = fs.f.steps
        act(fs)
        n = fs.f.steps - s0
        new = after(want)
        step = max(1, n // times)
        tried = 0
        for k in range(1, n, step):
            c = fs0.card.copy()
            fs = Fs(c)
            fs.do("MOUNT")
            fs.f.brk_at = fs.f.steps + k
            act(fs)
            fs.f.brk_at = None
            tried += 1
            # a program that Ctrl-C ends leaves its files open: closed here, unwritten
            fs.do(": ALL-SHUT #H 0 DO H-TAB I /H * + ABANDON LOOP ; ALL-SHUT")
            # the same session goes on: a change more, then memory and card must agree
            r = fs.do('S" later" (MKDIR)')
            check("Ctrl-C, %s, step %d: the next change" % (name, k), r, 0)
            mem, disk = fs.tree(), Fs(c).tree()
            t = dict(disk) if isinstance(disk, dict) else disk
            if isinstance(t, dict):
                t.pop("/later", None)
            check("Ctrl-C, %s, step %d: before or after" % (name, k), t == want or t == new, True)
            check("Ctrl-C, %s, step %d: memory and card the same" % (name, k), mem, disk)
        print("  Ctrl-C: %-16s %4d of %5d steps" % (name, tried, n))


def test_refused(fs0, want):
    """The card refuses a write, or is full: the file stays, its name is free."""
    for what in ("data refused", "card full"):
        c = fs0.card.copy()
        fs = Fs(c)
        fs.do("MOUNT")
        hi = fs.v("HI-AT")
        dlo, dhi = fs.v("D-LO"), fs.v("D-HI")
        if what == "data refused":
            c.refuse = lambda s: s >= dlo * 8
            r = -34
        else:
            fs.do("%d D-LO ! %d D-HI ! 0 SM-AT ! 0 SM-END ! TRUE NO-GAP !" % (hi, hi))
            r = -271
        for _ in range(12):             # more often than files can be open
            check("%s: a change" % what, fs.change("d4/f4.txt", 5, b"XX"), r)
        c.refuse = lambda s: False
        fs.do("%d D-LO ! %d D-HI ! FALSE NO-GAP ! SM-REST" % (dlo, dhi))
        check("  HI-AT as before", fs.v("HI-AT"), hi)
        check("  the files as before", fs.tree(), want)
        check("  then it works", fs.change("d4/f4.txt", 5, b"XX"), 0)
        w = dict(want)
        w["/d4/f4.txt"] = w["/d4/f4.txt"][:5] + b"XX" + w["/d4/f4.txt"][7:]
        check("  it is changed", fs.tree(), w)
        check("  a new file with its name", fs.save("d4/f4.txt", b"abc"), 0)
        w["/d4/f4.txt"] = b"abc"
        check("  on the card", Fs(c).tree(), w)
    # the log refused: nothing is changed, and the table is the card's again
    for name, act, after in change_list(fs0):
        c = fs0.card.copy()
        fs = Fs(c)
        fs.do("MOUNT")
        lo = fs.v("LOG-LO") * 8
        c.refuse = lambda s: s < fs.v("D-LO") * 8
        check("the log refused, %s" % name, act(fs), -34)
        c.refuse = lambda s: False
        check("  as before", fs.tree(), want)
        check("  break key on", fs.f.nobrk, 0)
        check("  then it works", act(fs), 0)
        check("  done", Fs(c).tree(), after(want))


def test_undelete(fs0, want):
    c = fs0.card.copy()
    fs = Fs(c)
    w = dict(want)
    del w["/d5/f5.txt"]
    check("deleted", fs.do('S" d5/f5.txt" (DEL)'), 0)
    check("  away", Fs(c).tree(), w)
    check("UNDELETE", fs.do('S" d5/f5.txt" (UNDELETE)'), 0)
    check("  back", fs.tree(), want)
    fs = Fs(c)
    check("  on the card", fs.tree(), want)
    fs.do("CHECKPOINT")
    spoil(c, block_lba(fs, fs.v("LOG-CK")))
    check("  from the checkpoint before", Fs(c).tree(), want)
    # a file in pieces: two files of an unknown size that grow in turns
    fs = Fs(c)
    fs.f.evaluate("""VARIABLE H1 VARIABLE H2 CREATE PB 65536 ALLOT
      : GROW2 S" p1.bin" R/W CREATE-FILE THROW H1 !  S" p2.bin" R/W CREATE-FILE THROW H2 !
        150 0 DO PB 65536 I 1+ FILL
            PB 65536 H1 @ WRITE-FILE THROW  PB 65536 H2 @ WRITE-FILE THROW LOOP
        H1 @ CLOSE-FILE THROW  H2 @ CLOSE-FILE THROW ;""")
    check("files in pieces", fs.do("GROW2"), 0)
    p = b"".join(bytes([i + 1]) * 65536 for i in range(150))
    w = dict(want, **{"/p1.bin": p, "/p2.bin": p})
    check("  whole", Fs(c).tree(), w)
    fs = Fs(c)
    fs.do("MOUNT")
    check("  more pieces than one", fs.do('S" p2.bin" FIND E E-MORE @ 0= THROW'), 0)
    check("  deleted", fs.do('S" p2.bin" (DEL)'), 0)
    check("  UNDELETE", fs.do('S" p2.bin" (UNDELETE)'), 0)
    check("  back", Fs(c).tree(), w)


def test_random(fs0, want, seed):
    """Writes, appends and new lengths at random, through open files too, against a model."""
    import random
    rnd = random.Random(seed)
    c = fs0.card.copy()
    fs = Fs(c)
    fs.words()
    fs.f.evaluate("""VARIABLE RH  : ROPEN R/W OPEN-FILE THROW RH ! ;
      : RPUT ( a n pos -- ) 0 RH @ REPOSITION-FILE THROW RH @ WRITE-FILE THROW ;
      : RGET ( a n pos -- ) 0 RH @ REPOSITION-FILE THROW RH @ READ-FILE THROW DROP ;""")
    f = fs.f
    want = dict(want)
    size = (0, 1, 100, 4095, 4096, 4097, 20000, 32768, 65536, 120000, 400000)
    most = 1
    a, e = f.allocate(1 << 20)
    for step in range(60):
        name = rnd.choice(("log.txt", "log2.txt", "n1.txt"))
        b = bytearray(want["/" + name])
        place = rnd.random() < 0.1
        check("open", fs.do('S" %s" %s' % (name, "ROPEN" if not place else
                                           "R/W IN-PLACE OPEN-FILE THROW RH !")), 0)
        for _ in range(rnd.randrange(1, 7)):
            what = rnd.random()
            near = max(0, len(b) - rnd.choice((0, 0, 0, 1, 5000, 40000, 300000, 1 << 21)))
            if what < 0.5:
                d = data(min(rnd.choice(size), max(0, 900000 - near)), rnd.randrange(256))
                f.m[a:a + len(d)] = d
                check("write", fs.do("%d %d %d RPUT" % (a, len(d), near)), 0)
                b[near:near + len(d)] = d
            elif what < 0.65:
                n = rnd.choice((near, min(900000, len(b) + rnd.choice(size))))
                check("resize", fs.do("%d 0 RH @ RESIZE-FILE THROW" % n), 0)
                b = b[:n] + bytes(max(0, n - len(b)))
            elif what < 0.75:
                check("flush", fs.do("RH @ FLUSH-FILE THROW"), 0)
                want["/" + name] = bytes(b)
            elif what < 0.8:
                check("checkpoint", fs.do("CHECKPOINT"), 0)
            elif what < 0.85:           # something behind it: the next growth is a new piece
                d = data(3000, step)
                check("save", fs.save("other.txt", d), 0)
                want["/other.txt"] = d
            else:
                at = rnd.randrange(len(b) + 1)
                n = min(len(b) - at, rnd.choice(size))
                check("read", fs.do("%d %d %d RGET" % (a, n, at)), 0)
                check("  what was read", f.get(a, n) == b[at:at + n], True)
            check("  the length", fs.do("RH @ FILE-SIZE THROW DROP"), 0)
            check("  is", f.ds[-1], len(b))
        if not place and rnd.random() < 0.15:
            check("forgotten", fs.do("RH @ ABANDON"), 0)
        else:
            check("close", fs.do("RH @ CLOSE-FILE THROW"), 0)
            want["/" + name] = bytes(b)
        most = max(most, fs.runs(name))
        if step % 4 == 3:
            check("random %d, step %d: memory" % (seed, step), fs.tree(), want)
            check("random %d, step %d: card" % (seed, step), Fs(c).tree(), want)
            # no block has two owners, none of them is beyond HI-AT
            own = []
            for row in range(1, fs.v("FS-ROWS")):
                e = fs.v("FS-TAB") + row * 128
                if f.m[e + 27]:
                    check("  none left open", f.m[e + 27], 1)
                    own += [(f.at(e + 8), f.at(e + 12))] if f.at(e + 12) else []
            own.sort()
            check("  no block twice", all(x + n <= y for (x, n), (y, _) in zip(own, own[1:])), True)
            check("  below HI-AT", sum(own[-1]) <= fs.v("HI-AT"), True)
    print("  random %d: 60 rounds, up to %d pieces" % (seed, most))


def test_append(fs0, want):
    """A file that grows by little: what is written each time, its pieces; UNDELETE."""
    c = fs0.card.copy()
    fs = Fs(c)
    fs.do("MOUNT")
    b = want["/log2.txt"]
    top = 0
    for i in range(150):
        d = data(9000, i)
        n = c.writes
        check("append", fs.append("log2.txt", d), 0)
        b += d
        top = max(top, c.writes - n)
    w = dict(want, **{"/log2.txt": b})
    runs = fs.runs("log2.txt")
    check("150 appends", Fs(c).tree(), w)
    check("  not many pieces", runs < 10, True)
    check("  little was written each time", top * 512 < 340000, True)
    print("  150 appends of 9000 bytes: %d pieces, at most %d KB written" % (runs, top // 2))
    check("  deleted", fs.do('S" log2.txt" (DEL)'), 0)
    check("  UNDELETE", fs.do('S" log2.txt" (UNDELETE)'), 0)
    check("  back", Fs(c).tree(), w)
    # a piece written over since: it must not come back
    e = [fs.v("FS-TAB") + r * 128 for r in range(1, fs.v("FS-ROWS"))]
    p = max((fs.f.at(x + 36), fs.f.at(x + 8)) for x in e if fs.f.m[x + 24] == 255)[1]
    check("  deleted", fs.do('S" log2.txt" (DEL)'), 0)
    check("  a file over its last piece", fs.do('%d 1 5 21 0 0 S" over" (ADD)' % p), 0)
    check("  no UNDELETE", fs.do('S" log2.txt" (UNDELETE)'), -266)
    check("a new one", fs.append("fresh.txt", b"abc"), 0)
    check("  written on", fs.append("fresh.txt", b"def"), 0)
    t = Fs(c).tree()
    check("  there", t["/fresh.txt"], b"abcdef")
    hi = fs.v("D-HI")
    fs.do("HI-AT @ D-HI !")
    n = (fs.do("FREE-BLKS") or fs.f.ds[-1]) * 4096 + 400000
    check("no room", fs.resize("log.txt", n), -271)
    fs.do("%d D-HI !" % hi)
    check("  as before", Fs(c).tree()["/log.txt"], want["/log.txt"])
    check("read only", fs.do('S" log.txt" R/O OPEN-FILE THROW 5 0 ROT RESIZE-FILE THROW'), -283)
    # while it is written something is put behind it again and again: with more than 15
    # pieces the next write copies all of it into one row (one block of the log holds 31)
    for k, runs in ((3, 2), (17, 1)):
        c = fs0.card.copy()
        fs = Fs(c)
        check("many pieces", fs.do("""S" log2.txt" APPEND-FILE THROW
            S" ABCDE" 2 PICK WRITE-FILE THROW
            : MANY %d 0 DO 8 HI-AT +!  DUP H-ROW @ GROW LOOP ; MANY
            S" FGH" 2 PICK WRITE-FILE THROW  CLOSE-FILE THROW""" % k), 0)
        check("  how many", fs.runs("log2.txt"), runs)
        check("  whole", Fs(c).tree(), dict(want, **{"/log2.txt": want["/log2.txt"] + b"ABCDEFGH"}))


def test_lines(fs0, want):
    """READ-LINE against the same done in Python: LF, CR LF, long lines, the buffer's end."""
    import random
    rnd = random.Random(5)
    fs = Fs(fs0.card.copy())
    f = fs.f
    buf, e = f.allocate(4096)
    f.evaluate("VARIABLE LH  : LINE1 ( a u -- u2 f ) LH @ READ-LINE THROW ;")
    texts = [b"", b"\n", b"\r\n", b"abc", b"abc\r", b"\r\r\n\nx\r\n", b"a\rb\n",
             b"x" * 32767 + b"\r\nafter", b"x" * 32766 + b"\r\nafter", b"x" * 32768 + b"\nq\n"]
    for _ in range(8):
        texts.append(b"".join(bytes(rnd.choice(b"ab \r") for _ in range(rnd.choice((0, 3, 60, 300))))
                              + rnd.choice((b"\n", b"\r\n")) for _ in range(700)))
    for k, text in enumerate(texts):
        check("save", fs.save("lines.txt", text), 0)
        for u in (1, 7, 80, 255, 4096):
            if u < 80 and len(text) > 20000:
                continue
            check("open", fs.do('S" lines.txt" R/O OPEN-FILE THROW LH !'), 0)
            pos = 0
            while True:
                part = text[pos:pos + u]
                i = part.find(b"\n")
                if i >= 0:
                    pos += i + 1
                    line = part[:i - 1] if part[:i].endswith(b"\r") else part[:i]
                else:
                    pos += len(part)
                    line = part
                r = fs.do("%d %d LINE1" % (buf, u))
                got = (r, f.ds[-1] != 0, f.get(buf, f.ds[-2]))
                check("text %d, lines of %d, up to byte %d" % (k, u, pos), got, (0, part != b"", line))
                if part == b"" or got[2] != line:
                    break
            check("  none for 0 characters", (fs.do("%d 0 LINE1" % buf), f.ds[-1] != 0), (0, True))
            check("close", fs.do("LH @ CLOSE-FILE THROW"), 0)
    print("  READ-LINE: %d texts" % len(texts))


def part(job):
    """One part of the tests, in a process of its own: what it printed, checks, failures."""
    import contextlib
    import io
    name, args = job
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            fs0, want = standard()
            globals()[name](fs0, want, *args)
        except (Exception, SystemExit) as e:          # the old file system has not all the words
            check("%s%r ended" % (name, args), "%s %s" % (type(e).__name__, e), "")
    return out.getvalue(), CHECKS, FAILS


def main():
    global SRC
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--breaks", type=int, default=100,
                    help="Ctrl-C at so many steps of each change (default 100)")
    ap.add_argument("--random", type=int, default=6,
                    help="so many runs of writes and new lengths at random (default 6)")
    ap.add_argument("--source", default=SRC, help="another file.fb")
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2))
    a = ap.parse_args()
    os.environ["FILETEST_SRC"] = a.source
    jobs = [("test_log", ()), ("test_refused", ()), ("test_undelete", ()),
            ("test_append", ()), ("test_lines", ())]
    jobs += [("test_power", (i,)) for i in range(12)]
    jobs += [("test_random", (i,)) for i in range(a.random)]
    jobs += [("test_break", (a.breaks, i)) for i in range(12)]
    print("the file system on a card in the PC's memory")
    checks = fails = 0
    with multiprocessing.Pool(a.jobs, maxtasksperchild=1) as pool:
        for text, n, bad in pool.imap(part, jobs):
            sys.stdout.write(text)
            sys.stdout.flush()
            checks, fails = checks + n, fails + bad
    print("%d checks, %s" % (checks, "all right" if not fails else "%d FAILED" % fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
