#!/usr/bin/env python3
"""mp3gen.py: writes the MP3 decoder's transforms into source/mp3.fb.

    python tools/mp3gen.py source/mp3.fb        (make mp3gen)

The blocks "MP3: DCT ..." and "MP3: IMDCT ..." of mp3.fb are straight code
for the flo32's assembler: too long to write by hand, and quick because no loop,
no index and no needless load is in them. This program makes them:

- DCT32    the 32 subbands of a slot -> 32 cosine sums (Lee's recursion)
- IMDCT36  a subband of a long block: 18 lines -> 18 samples, overlap 9
- IMDCT12  a subband of a short block: 3 x 6 lines -> 18 samples, overlap 9

Each is a list of operations (loads, sums, products by a constant). A
simple allocator gives them registers: the value needed last goes out first.
Before anything is written, the lists are run with random numbers and compared
with the textbook's formulas, and the largest factor by which a value can grow
is worked out: it must fit the 8 bits above the samples' 23.
"""
import math
import random
import re
import sys


class Graph:
    def __init__(self):
        self.ops, self.outs = [], []

    def op(self, *a):
        self.ops.append(a)
        return len(self.ops) - 1

    def load(self, base, i):
        return self.op('in', base, i)

    def add(self, a, b):
        return self.op('+', a, b)

    def sub(self, a, b):
        return self.op('-', a, b)

    def mul(self, a, c):
        return self.op('*', a, c)

    def win(self, a, i):              # by entry i of the window's table
        return self.op('w', a, i)

    def out(self, v, where):
        self.outs.append((v, where))

    @staticmethod
    def args(o):
        return {'in': (), '*': o[1:2], 'w': o[1:2]}.get(o[0], o[1:3])

    def run(self, mem, window=None):
        """the outputs for the inputs mem[base][i]"""
        v = []
        for o in self.ops:
            k = o[0]
            v.append(mem[o[1]][o[2]] if k == 'in' else v[o[1]] + v[o[2]] if k == '+'
                     else v[o[1]] - v[o[2]] if k == '-' else v[o[1]] * o[2] if k == '*'
                     else v[o[1]] * window[o[2]])
        return [(v[a], w) for a, w in self.outs]

    def growth(self):
        """the largest sum of the factors of the inputs in any value"""
        inputs = [i for i, o in enumerate(self.ops) if o[0] == 'in']
        rows, most = [], 0
        for i, o in enumerate(self.ops):
            k = o[0]
            if k == 'in':
                r = [1.0 if i == j else 0.0 for j in inputs]
            elif k in '+-':
                s = 1 if k == '+' else -1
                r = [a + s * b for a, b in zip(rows[o[1]], rows[o[2]])]
            else:
                c = o[2] if k == '*' else 1
                r = [a * c for a in rows[o[1]]]
            rows.append(r)
            most = max(most, sum(map(abs, r)))
        return most

    def code(self, nregs, inp, spill, store, shifts):
        """the instructions. inp(base, i), spill(n): operands of a load;
        store(where, reg): the instructions of an output; shifts: registers
        that hold a shift count"""
        ops, order, seen = self.ops, [], set()

        def visit(v):
            if v in seen:
                return
            seen.add(v)
            for a in self.args(ops[v]):
                visit(a)
            order.append(('op', v))
        for v, w in self.outs:
            visit(v)
            order.append(('st', v, w))
        uses = {}
        for t, o in enumerate(order):
            for a in ([o[1]] if o[0] == 'st' else self.args(ops[o[1]])):
                uses.setdefault(a, []).append(t)
        reg, free, slot, slots, code = {}, ['R%d' % i for i in range(nregs)], {}, list(range(32)), []

        def after(v, t):
            return next((u for u in uses.get(v, []) if u >= t), None)

        def get(t, keep):
            if free:
                return free.pop(0)
            v = max((v for v in reg if v not in keep), key=lambda v: after(v, t) or 1e9)
            r = reg.pop(v)
            if ops[v][0] != 'in' and v not in slot:
                slot[v] = slots.pop(0)
                code.append('%s %s STR3,' % (r, spill(slot[v])))
            return r

        def need(v, t, keep):
            if v not in reg:
                r = get(t, keep)
                reg[v] = r
                code.append('%s %s LDR3,' % (r, inp(*ops[v][1:]) if ops[v][0] == 'in' else spill(slot[v])))
            return reg[v]

        def drop(t, vs):
            for v in vs:
                if after(v, t + 1) is None and v in reg:
                    free.insert(0, reg.pop(v))
                    if v in slot:
                        slots.append(slot.pop(v))
        for t, o in enumerate(order):
            if o[0] == 'st':
                code += store(o[2], need(o[1], t, ()))
                drop(t, [o[1]])
                continue
            v, a = o[1], self.args(ops[o[1]])
            k = ops[v][0]
            if k == 'in':
                continue
            regs = [need(x, t, a) for x in a]
            drop(t, a)
            d = get(t, ())
            reg[v] = d
            if k in '+-':
                code.append('%s %s %s %s' % (d, regs[0], regs[1], 'ADD3,' if k == '+' else 'SUB3,'))
                continue
            s = 0
            if k == '*':
                while abs(ops[v][2]) >= 2 ** s:
                    s += 1
                code.append('%d LIT,' % round(ops[v][2] * 2 ** (31 - s)))
            else:
                code.append('T R24 %d LDR3,' % (4 * ops[v][2]))
            code += ['S %s MOV2,' % regs[0], 'SMUL,']
            code.append('%s S S ADD3,' % d if s == 0 else '%s S %s LSL3,' % (d, shifts[s + 1]))
        return code


def dct32():
    g = Graph()

    def dct(x):
        n = len(x)
        if n == 1:
            return x
        e = [g.add(x[i], x[n - 1 - i]) for i in range(n // 2)]
        o = [g.sub(x[i], x[n - 1 - i]) for i in range(n // 2)]
        o = dct([g.mul(v, 1 / (2 * math.cos(math.pi * (2 * i + 1) / (2 * n)))) for i, v in enumerate(o)])
        e, r = dct(e), []
        for k in range(n // 2):
            r += [e[k], g.add(o[k], o[k + 1]) if k < n // 2 - 1 else o[k]]
        return r
    r = dct([g.load(0, k) for k in range(32)])
    for k in sorted(range(32), key=lambda k: int(format(k, '05b')[::-1], 2)):
        g.out(r[k], k)
    return g


def dct3_9(g, y):
    a, s, m = g.add, g.sub, g.mul
    s0, s2, s4, s6, s8 = y[0::2]
    t0 = a(s0, m(s6, .5))
    s0 = s(s0, s6)
    t4 = m(a(s4, s2), math.cos(math.pi / 9))
    t2 = m(a(s8, s2), math.cos(2 * math.pi / 9))
    s6 = m(s(s4, s8), math.cos(4 * math.pi / 9))
    s4 = a(s4, s(s8, s2))
    s2 = s(s0, m(s4, .5))
    y4 = a(s4, s0)
    s8 = a(s(t0, t2), s6)
    s0 = a(s(t0, t4), t2)
    s4 = s(a(t0, t4), s6)
    s1, s3, s5, s7 = y[1::2]
    h = math.sqrt(3) / 2
    s3 = m(s3, h)
    t0 = m(a(s5, s1), math.cos(math.pi / 18))
    t4 = m(s(s5, s7), math.cos(7 * math.pi / 18))
    t2 = m(a(s1, s7), math.cos(5 * math.pi / 18))
    s1 = m(s(s(s1, s5), s7), h)
    s5 = s(s(t0, s3), t2)
    s7 = s(s(t4, s3), t0)
    s3 = s(a(t4, s3), t2)
    return [s(s4, s7), a(s2, s1), s(s0, s3), a(s8, s5), y4, s(s8, s5), a(s0, s3), s(s2, s1), a(s4, s7)]


def neg(g, zero, v):
    return g.sub(zero, v)


def imdct36():
    g = Graph()
    x = [g.load(0, i) for i in range(18)]
    ov = [g.load(1, i) for i in range(9)]
    # co with its sign turned (no negations needed), si as it is
    co, si = [None] * 9, [None] * 9
    co[0], si[0] = x[0], x[17]
    for i in range(4):
        si[8 - 2 * i] = g.sub(x[4 * i + 1], x[4 * i + 2])
        co[1 + 2 * i] = g.add(x[4 * i + 1], x[4 * i + 2])      # the sign: below
        si[7 - 2 * i] = g.sub(x[4 * i + 4], x[4 * i + 3])
        co[2 + 2 * i] = g.add(x[4 * i + 3], x[4 * i + 4])
    # the true co = -co[0], +co[odd], -co[even]: dct3_9 of it is -(dct3_9 of co
    # with the odd ones negated), and that is -(the result read backwards)
    co = dct3_9(g, co)[::-1]
    si = dct3_9(g, si)
    for i in range(9):
        a = math.pi / 72 * (2 * i + 19)
        c, s = math.sin(a), math.cos(a)
        odd = i & 1
        # sum = -co * s + (-1)^i si * c;  the new overlap = -co * c - (-1)^i si * s
        p, q = g.mul(si[i], c), g.mul(co[i], s)
        total = g.add(p, q) if odd else g.sub(p, q)            # +- the sum
        p, q = g.mul(co[i], c), g.mul(si[i], s)
        lap = g.sub(q, p) if odd else g.add(p, q)
        o1, o2 = g.win(ov[i], i), g.win(ov[i], 9 + i)
        w1, w0 = g.win(total, 9 + i), g.win(total, i)
        if odd:                                                # sum = -total
            g.out(g.add(o1, w1), ('a', i))
            g.out(g.sub(o2, w0), ('b', i))
        else:
            g.out(g.sub(o1, w1), ('a', i))
            g.out(g.add(o2, w0), ('b', i))
        g.out(lap, ('o', i, 1 if odd else -1))
    return g


def imdct12():
    g = Graph()
    x = [g.load(0, i) for i in range(18)]
    ov = [g.load(1, i) for i in range(9)]
    r3 = math.sqrt(3) / 2

    def idct3(x0, x1, x2):
        m1, a1 = g.mul(x1, r3), g.sub(x0, g.mul(x2, .5))
        return [g.add(a1, m1), g.add(x0, x2), g.sub(a1, m1)]

    def one(x, lap):
        # -co of the formulas (co[0] = -x0, so co = -idct3(x0, -(x6 + x3), -(..)))
        nco = idct3(x[0], g.sub(x0z, g.add(x[2], x[1])), g.sub(x0z, g.add(x[4], x[3])))
        si = idct3(x[5], g.sub(x[4], x[3]), g.sub(x[2], x[1]))
        a, b, new = [None] * 3, [None] * 3, [None] * 3
        for i in range(3):
            t = math.pi / 24 * (2 * i + 7)
            c, s = math.sin(t), math.cos(t)
            p, q = g.mul(si[i], c), g.mul(nco[i], s)
            total = g.sub(x0z, g.add(p, q)) if i == 1 else g.sub(p, q)
            p, q = g.mul(nco[i], c), g.mul(si[i], s)
            new[i] = g.sub(q, p) if i == 1 else g.sub(x0z, g.add(p, q))
            w0, w1 = math.sin(math.pi / 24 * (11 - 2 * i)), math.sin(math.pi / 24 * (2 * i + 1))
            # the window: rising part sin(pi/24 (2i+1)) .. of 6
            a[i] = g.sub(g.mul(lap[i], w0), g.mul(total, w1))
            b[i] = g.add(g.mul(lap[i], w1), g.mul(total, w0))
        return a + b[::-1], new
    x0z = g.op('-', ov[0], ov[0])                              # a 0
    d1, l = one(x[0::3], ov[6:9])
    d2, l = one(x[1::3], l)
    d3, l = one(x[2::3], l)
    for i, v in enumerate(ov[:6] + d1 + d2):
        g.out(v, ('s', i))
    for i, v in enumerate(d3 + l):
        g.out(v, ('o', i, 1))
    return g


SLOPE = [[math.cos(math.pi / 72 * (2 * i + 1)) for i in range(9)] + [math.sin(math.pi / 72 * (2 * i + 1)) for i in range(9)],
         [1.0] * 6 + [math.cos(math.pi / 24 * (2 * i + 1)) for i in range(3)] + [0.0] * 6 + [math.sin(math.pi / 24 * (2 * i + 1)) for i in range(3)]]


def check():
    rnd = random.Random(1)
    big = {}
    d = dct32()
    x = [rnd.uniform(-1, 1) for _ in range(32)]
    e = max(abs(v - sum(x[k] * math.cos(math.pi / 64 * (2 * k + 1) * m) for k in range(32))) for v, m in d.run([x]))
    assert e < 1e-9, e
    big['DCT32'] = d.growth()
    sin = lambda i, n: math.sin(math.pi / n * (i + .5))
    W = {0: [sin(i, 36) for i in range(36)],
         1: [sin(i, 36) for i in range(18)] + [1] * 6 + [sin(i - 18, 12) for i in range(24, 30)] + [0] * 6,
         3: [0] * 6 + [sin(i - 6, 12) for i in range(6, 12)] + [1] * 6 + [sin(i, 36) for i in range(18, 36)]}
    lng, short = imdct36(), imdct12()
    big['IMDCT36'], big['IMDCT12'] = lng.growth(), short.growth()
    old, ov = [0.0] * 18, [0.0] * 9
    for t in (0, 0, 1, 2, 2, 3, 0, 1, 2, 3, 0):               # the kinds of blocks, as they follow
        x = [rnd.uniform(-1, 1) for _ in range(18)]
        if t == 2:
            y = [0.0] * 36
            for w in range(3):
                for i in range(12):
                    y[6 + 6 * w + i] += sin(i, 12) * sum(x[w + 3 * k] * math.cos(math.pi / 24 * (2 * i + 7) * (2 * k + 1)) for k in range(6))
        else:
            y = [W[t][i] * sum(x[k] * math.cos(math.pi / 72 * (2 * i + 19) * (2 * k + 1)) for k in range(18)) for i in range(36)]
        want, old = [a + b for a, b in zip(y, old)], y[18:]
        got = [0.0] * 18
        new = [0.0] * 9
        for v, w in (short if t == 2 else lng).run([x, ov], SLOPE[t == 3]):
            if w[0] == 'o':
                new[w[1]] = v * w[2]
            else:
                got[w[1] if w[0] in 'as' else 17 - w[1]] = v
        ov = new
        e = max(abs(a - b) for a, b in zip(got, want))
        assert e < 1e-9, (t, e, got, want)
    return big


def pack(words, width=71):
    lines, q = [], ''
    for w in words:
        if len(q) + len(w) + 1 > width:
            lines.append(q)
            q = ''
        q += (' ' if q else '') + w
    return lines + [q]


def blocks(title, name, stack, head, code, tail):
    """a CODE word as .fb blocks of at most 54 lines"""
    lines = ['CODE %s %s' % (name, stack)] + pack(head) + pack(code) + pack(tail) + ['END-CODE']
    out = []
    for n, i in enumerate(range(0, len(lines), 54)):
        out.append('@block title="%s%s" type=part' % (title, ' %d' % (n + 1) if n else ''))
        if n == 0:
            out.append('// made by ../tools/mp3gen.py: not to be changed by hand')
        out += lines[i:i + 54]
    return out


def main():
    big = check()
    for n, v in big.items():
        print('%-8s right; a value grows by %.0f at most' % (n, v))
    text = {'DCT': [], 'IMDCT': []}
    d = dct32()
    code = d.code(24, lambda b, i: 'R28 %d' % (4 * i - 64), lambda n: 'R29 %d' % (4 * n),
                  lambda w, r: ['%s R29 %d STR3,' % (r, 4 * w - 128)], {2: 'R24', 3: 'R25', 4: 'R26', 5: 'R27'})
    print('DCT32    %d instructions' % len(code))
    text['DCT'] += blocks('MP3: DCT', 'DCT32', '( in tmp -- )',
                   ['R28 S MOV2,', 'R28 64 ADDI2,', 'R29 T MOVR,', 'R24 2 MOVI2,', 'R25 3 MOVI2,', 'R26 4 MOVI2,', 'R27 5 MOVI2,'],
                   code, ['DROP,', 'DROP,', 'RET,'])
    head = ['R24 T MOVR,', 'R26 S MOV2,', 'DROP,', 'DROP,', 'R28 S MOV2,', 'R29 T MOVR,', 'R25 127 MOVI2,', 'R25 INCR,']
    inp = lambda b, i: ('R28 %d' if b == 0 else 'R29 %d') % (4 * i)
    spill = lambda n: 'R23 %d' % (4 * n)

    def store(w, r):
        if w[0] == 'a':
            return ['%s R26 STR,' % r, 'R26 R25 ADD2,']
        if w[0] == 'b':
            return ['%s R27 STR,' % r, 'R27 R25 SUB2,']
        if w[0] == 's':
            return ['%s R26 STR,' % r, 'R26 R25 ADD2,']
        return (['T %s MOVR,' % r, 'NEG,', '%s T MOVR,' % r] if w[2] < 0 else []) + ['%s R29 %d STR3,' % (r, 4 * w[1])]
    for name, g in (('IMDCT36', imdct36()), ('IMDCT12', imdct12())):
        code = g.code(23, inp, spill, store, {})
        print('%s  %d instructions' % (name, len(code)))
        h = head + ['R23 XTMP LDA,'] + (['R27 2176 LDA,', 'R27 R26 ADD2,'] if name == 'IMDCT36' else [])
        text['IMDCT'] += blocks('MP3: ' + name, name, '( in lap out window -- )', h, code, ['DROP,', 'DROP,', 'RET,'])
    q = lambda v: min(2 ** 31 - 1, round(v * 2 ** 31))
    text['IMDCT'] += ['@block title="MP3: IMDCT windows" type=part', 'CREATE SLOPES   // the two windows of IMDCT36, 18 cells each'] + pack(['%d ,' % q(v) for s in SLOPE for v in s])
    if len(sys.argv) < 2:
        return
    fn = sys.argv[1]
    src = open(fn, encoding='utf-8', newline='').read()
    crlf = '\r\n' in src
    src = src.replace('\r\n', '\n')
    for kind in ('DCT', 'IMDCT'):
        parts = re.split(r'(?m)^(?=@block )', src)
        old = [i for i, p in enumerate(parts) if p.startswith('@block title="MP3: %s' % kind)]
        assert old, 'no block "MP3: %s" in %s' % (kind, fn)
        new = '\n'.join(text[kind]) + '\n'
        src = ''.join(parts[:old[0]]) + new + ''.join(parts[old[-1] + 1:])
    open(fn, 'w', encoding='utf-8', newline='').write(src.replace('\n', '\r\n') if crlf else src)


if __name__ == '__main__':
    main()
