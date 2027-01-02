#!/usr/bin/env python3
"""moondata.py: the orbits of the moons in SKYVIEW, as source blocks.

  python tools/moondata.py DIR [../gui/lcars/skyview.fb]

DIR keeps the vectors of JPL Horizons (https://ssd.jpl.nasa.gov/horizons/): 3000 places of each
moon from its planet, 1950 to 2050, and 1500 in half a year. What is missing there is fetched,
one request after the other (a minute). Each orbit is then fitted to them: a plane, a mean
motion, and the sines that are needed to come within 0.25" (root mean square, seen from the
earth when it is nearest) for the longitude, the distance and the height above the plane.
The blocks whose titles begin with "SKYVIEW: orbits of moons" are written anew in the .fb
file, at the place of the first one. Only needed to change what is in them.
"""
import cmath
import math
import multiprocessing as mp
import os
import re
import sys
import urllib.parse
import urllib.request

DIR = sys.argv[1] if len(sys.argv) > 1 else "."
TITLE = "SKYVIEW: orbits of moons"
# number at JPL (the first digit: the planet), name, radius in km, 1: a dot of 5 pixels (mag < 9)
MOONS = [("401", "Phobos", 11, 0), ("402", "Deimos", 6, 0),
         ("501", "Io", 1822, 1), ("502", "Europa", 1561, 1), ("503", "Ganymede", 2634, 1),
         ("504", "Callisto", 2410, 1),
         ("601", "Mimas", 198, 0), ("602", "Enceladus", 252, 0), ("603", "Tethys", 531, 0),
         ("604", "Dione", 561, 0), ("605", "Rhea", 764, 0), ("606", "Titan", 2575, 1),
         ("607", "Hyperion", 135, 0), ("608", "Iapetus", 735, 0),
         ("701", "Ariel", 579, 0), ("702", "Umbriel", 585, 0), ("703", "Titania", 789, 0),
         ("704", "Oberon", 761, 0), ("801", "Triton", 1353, 0)]
AU = 149597870.7
T0 = 2451543.5                              # SINCE counts from here, TT
DIST = {4: 0.5, 5: 4.2, 6: 8.5, 7: 18.2, 8: 29}         # the nearest, AU


def fetch():
    for m, name, *_ in MOONS:
        for part, a, b, n in ("a", "1950-01-01", "2050-01-01", 3000), ("b", "2020-01-01", "2020-07-01", 1500):
            f = os.path.join(DIR, m + part + ".txt")
            if os.path.exists(f) and "$$SOE" in open(f).read():
                continue
            q = dict(format="text", COMMAND="'%s'" % m, CENTER="'500@%s99'" % m[0], EPHEM_TYPE="VECTORS",
                     START_TIME="'%s'" % a, STOP_TIME="'%s'" % b, STEP_SIZE="'%d'" % n, VEC_TABLE="'1'",
                     REF_PLANE="FRAME", OUT_UNITS="KM-S", CSV_FORMAT="YES", OBJ_DATA="NO")
            with urllib.request.urlopen("https://ssd.jpl.nasa.gov/api/horizons.api?"
                                        + urllib.parse.urlencode(q), timeout=60) as r:
                text = r.read().decode()
            if "$$SOE" not in text:
                raise SystemExit("%s: Horizons says\n%s" % (name, text[-500:]))
            open(f, "w").write(text)
            print("fetched", name, part, flush=True)


def read(name):
    o=[]; on=False
    for l in open(name):
        if l.startswith('$$SOE'): on=True; continue
        if l.startswith('$$EOE'): break
        if on:
            w=l.split(','); o.append((float(w[0])-T0,float(w[2]),float(w[3]),float(w[4])))
    return o


def dot(a,b): return sum(x*y for x,y in zip(a,b))


def normal(ps):        # the smallest eigenvector of the sum of r r: power iteration on trace - M
    M=[[sum(p[i]*p[j]/dot(p,p) for p in ps) for j in range(3)] for i in range(3)]
    # shift so that the smallest is the largest by far
    def inv(M):
        a,b,c=M[0];d,e,f=M[1];g,h,i=M[2]
        D=a*(e*i-f*h)-b*(d*i-f*g)+c*(d*h-e*g)
        return [[(e*i-f*h)/D,(c*h-b*i)/D,(b*f-c*e)/D],[(f*g-d*i)/D,(a*i-c*g)/D,(c*d-a*f)/D],[(d*h-e*g)/D,(b*g-a*h)/D,(a*e-b*d)/D]]
    I=inv(M); v=[.3,.5,.8]
    for _ in range(60):
        v=[dot(r,v) for r in I]; s=math.sqrt(dot(v,v)); v=[x/s for x in v]
    return v


def solve(A,b):
    n=len(b); A=[r[:]+[x] for r,x in zip(A,b)]
    for i in range(n):
        p=max(range(i,n),key=lambda k:abs(A[k][i])); A[i],A[p]=A[p],A[i]
        for k in range(i+1,n):
            f=A[k][i]/A[i][i]
            for j in range(i,n+1): A[k][j]-=f*A[i][j]
    x=[0]*n
    for i in reversed(range(n)): x[i]=(A[i][n]-sum(A[i][j]*x[j] for j in range(i+1,n)))/A[i][i]
    return x


def lsq(cols,y):
    return solve([[dot(a,b) for b in cols] for a in cols],[dot(a,y) for a in cols])


def fft(a):
    n=len(a)
    if n==1: return a
    e,o=fft(a[::2]),fft(a[1::2]); r=[0]*n
    for k in range(n//2):
        w=cmath.exp(-2j*math.pi*k/n)*o[k]; r[k]=e[k]+w; r[k+n//2]=e[k]-w
    return r


def amp(ts,ys,f): 
    s=sum(y*cmath.exp(-2j*math.pi*f*t) for t,y in zip(ts,ys)); return 2*abs(s)/len(ts)


def find(ta,ya,tb,yb,fmax):
    """The strongest frequency, turns a day."""
    dt=(ta[-1]-ta[0])/(len(ta)-1); N=16384; n=len(ya)
    w=[y*(.5-.5*math.cos(2*math.pi*i/(n-1))) for i,y in enumerate(ya)]
    F=fft([complex(x) for x in w]+[0j]*(N-n))
    k=max(range(1,N//2+1),key=lambda k:abs(F[k])); f0=k/N/dt; fs=1/dt
    c=[abs(s*f0+m*fs) for m in range(0,int(fmax/fs)+2) for s in (1,-1)]
    c=[x for x in c if x<=fmax]
    span=tb[-1]-tb[0]
    # slow ones cannot be told apart in the short set: prefer what fits there best
    f=f0
    if len(c)>1: 
        mb=sum(yb)/len(yb)
        best=sorted(((amp(tb,[y-mb for y in yb],x) if x*span>1 else 0),x) for x in c)[-1]
        fa=2*abs(F[k])/n*2
        if best[0]>.4*fa: f=best[1]
    h=.5/(ta[-1]-ta[0]); lo,hi=f-h,f+h
    for _ in range(4):
        g=[lo+(hi-lo)*i/8 for i in range(9)]; b=max(g,key=lambda x:amp(ta,w,x)); d=(hi-lo)/8; lo,hi=b-d,b+d
    return abs((lo+hi)/2)


def terms(ta,ya,tb,yb,fmax,goal,most,base):
    """Sums of sines; base: the columns that go with them (1, t)."""
    fs=[]
    while True:
        def cols(t): return [[1.]*len(t)]+([[x/1e4 for x in t]] if base else [])+[[g(2*math.pi*f*x) for x in t] for f in fs for g in (math.sin,math.cos)]
        C=cols(ta); x=lsq(C,ya); ra=[y-sum(c[i]*v for c,v in zip(C,x)) for i,y in enumerate(ya)]
        Cb=cols(tb); rb=[y-sum(c[i]*v for c,v in zip(Cb,x)) for i,y in enumerate(yb)]
        rms=math.sqrt(dot(ra,ra)/len(ra))
        if rms<goal or len(fs)>=most: return x,fs,rms,ra
        fs.append(find(ta,ra,tb,rb,fmax))


def fit(m):
    A,B=read(os.path.join(DIR, m + 'a.txt')), read(os.path.join(DIR, m + 'b.txt'))
    P=normal([p[1:] for p in A[::3]])
    a,b=B[0][1:],B[1][1:]
    if dot(P,(a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]))<0: P=[-x for x in P]
    ra,de=math.atan2(P[1],P[0]),math.asin(P[2])
    X=(-math.sin(ra),math.cos(ra),0); Y=(-math.sin(de)*math.cos(ra),-math.sin(de)*math.sin(ra),math.cos(de))
    def conv(S):
        t=[p[0] for p in S]; r=[math.sqrt(dot(p[1:],p[1:])) for p in S]
        return t,[math.atan2(dot(p[1:],Y),dot(p[1:],X))/2/math.pi for p in S],r,[dot(p[1:],P)/q for p,q in zip(S,r)]
    ta,la,ra_,za=conv(A); tb,lb,rb_,zb=conv(B)
    u=[lb[0]]
    for x in lb[1:]: u.append(u[-1]+(x-u[-1])%1)
    tc=tb[0]; n=(u[-1]-u[0])/(tb[-1]-tb[0]); x=lsq([[1.]*len(tb),[t-tc for t in tb]],u); c0,n=x
    ua=[None]*len(ta)
    for span in (300,800,2500,7000,15000,30000):
        ix=[i for i,t in enumerate(ta) if abs(t-tc)<span]
        for i in ix: g=c0+n*(ta[i]-tc); ua[i]=g+(la[i]-g+.5)%1-.5
        tt=[ta[i]-tc for i in ix]; c0,n=lsq([[1.]*len(ix),tt],[ua[i] for i in ix])
    y=[v-n*t for v,t in zip(ua,ta)]
    g0=lsq([[1.]*len(ta)],y)[0]
    yb=[]
    for v,t in zip(lb,tb): g=g0+n*t; yb.append(g0+(v-g+.5)%1-.5)
    a=sum(ra_)/len(ra_); sec=a/(DIST[int(m[0])]*149597870.7)*206265
    goal=.25 if m!='401' else .6     # Phobos gets slowly faster: left out
    x,fl,rl,_=terms(ta,y,tb,yb,2.3*n,goal/sec/2/math.pi,9,True)
    z,fz,rz,_=terms(ta,za,tb,zb,2.3*n,goal/sec,5,False)
    L=[(math.hypot(x[2+2*i],x[3+2*i]),math.atan2(x[3+2*i],x[2+2*i])/2/math.pi%1,f) for i,f in enumerate(fl)]
    Z=[(math.hypot(z[1+2*i],z[2+2*i]),math.atan2(z[2+2*i],z[1+2*i])/2/math.pi%1,f) for i,f in enumerate(fz)]
    # the radius: on the longitude terms' own frequencies, as minus half the change of longitude
    C=[[1.]*len(ta)]+[[-math.cos(2*math.pi*(p+f*t)) for t in ta] for _,p,f in L]
    q=lsq(C,ra_); rr=[r-sum(c[i]*v for c,v in zip(C,q)) for i,r in enumerate(ra_)]
    R=[v/q[0] for v in q[1:]]
    res=dict(m=m,pole=(math.degrees(ra)%360,math.degrees(de)),a=q[0],L0=x[0]%1,n=n+x[1]/1e4,L=L,Z=Z,z0=z[0],R=R,
        sec=sec,rms=(rl*2*math.pi*sec,rz*sec,math.sqrt(dot(rr,rr)/len(rr))/q[0]*sec))
    return res


def turn(x):                                # a cell: an angle in turns
    x = round(x % 1 * 2 ** 32) % 2 ** 32
    return x - (x >> 31 << 32)


def rate(x):                                # turns a day, an eighth of it
    return round(x / 8 * 2 ** 32)


def main():
    fb = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "gui", "lcars", "skyview.fb")
    fetch()
    with mp.Pool(max(1, (os.cpu_count() or 2) // 2)) as pool:
        fits = pool.map(fit, [m[0] for m in MOONS])
    out = ["%d CONSTANT #MOONS   CREATE MOONS" % len(MOONS)]
    for (m, name, km, dot), r in zip(MOONS, fits):
        print("%-10s %6.1f\" from its planet, wrong by %.2f\" %.2f\" %.2f\"" % (name, r["sec"], *r["rms"]))
        ra, dec = r["pole"]
        rows = ["%d , %d , %d , %d , %d , // %s" % (int(m[0]), round(km / AU * 2 ** 24), dot, turn(ra / 360),
                                                 round(dec / 360 * 2 ** 32), name),
                "%d , %d , %d , %d , %d ," % (round(r["a"] / AU * 2 ** 36), turn(r["L0"]), rate(r["n"]),
                                              len(r["L"]), len(r["Z"]))]
        rows += ["  %d , %d , %d , %d ," % (round(a * 2 ** 32), turn(p), rate(f), round(e * 2 ** 30))
                 for (a, p, f), e in zip(r["L"], r["R"])]
        rows += ["  %d , %d , %d , 0 ," % (round(a * 2 ** 30), turn(p), rate(f)) for a, p, f in r["Z"]]
        out += rows
    out.append("0 ,")
    out.append("CREATE MOON-NAMES")
    names = [m[1] + "|" for m in MOONS]
    out += ['T," %s"' % "".join(names[i:i + 7]) for i in range(0, len(names), 7)] + ["ALIGN"]
    new = ['@block title="%s %d" type=part\n%s\n' % (TITLE, k + 1, "\n".join(out[i:i + 54]))
           for k, i in enumerate(range(0, len(out), 54))]
    text = open(fb, encoding="latin-1", newline="").read().replace("\r\n", "\n")
    parts = re.split(r"(?m)^(?=@block )", text)
    mine = [i for i, p in enumerate(parts) if p.startswith('@block title="' + TITLE)]
    shadow = parts[mine[0]].partition("@shadow\n")[2]     # its documentation stays
    new[0] += "@shadow\n" + shadow if shadow else ""
    parts = [p for i, p in enumerate(parts) if i not in mine]
    parts[mine[0]:mine[0]] = new
    open(fb, "w", encoding="latin-1", newline="\n").write("".join(parts))
    print("%d moons, %d blocks" % (len(MOONS), len(new)))


if __name__ == "__main__":
    main()
