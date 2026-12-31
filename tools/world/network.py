"""Stage 1 of the world bake: coast, river, terrain and the road graph.

Main roads are authored by hand as splines. Side streets are grown inside the blocks:
each block is cut by a curved street that leaves both sides at a right angle, until the
block has the size that its district wants. Units: metres. x = east, z = south, y = up.
"""
import math
import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon, MultiPolygon
from shapely.ops import polygonize, unary_union, substring
from scipy.ndimage import gaussian_filter, distance_transform_edt, map_coordinates

rng = np.random.default_rng(2203)
X0, X1, Z0, Z1 = -1200.0, 1200.0, -920.0, 920.0
RES = 2.0
NX, NZ = int((X1 - X0) / RES) + 1, int((Z1 - Z0) / RES) + 1
SEA = 0.0
HALF = {"main": 5.6, "street": 4.6, "lane": 3.7}
PAVE = {"main": 3.8, "street": 3.0, "lane": 0.0}


def spline(pts, step=4.0, closed=False):
    """Centripetal Catmull-Rom through pts."""
    p = np.asarray(pts, float)
    if closed:
        p = np.vstack([p[-1], p, p[0], p[1]])
    else:
        p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        a, b, c, d = p[i - 1:i + 3]
        t0 = 0.0
        t1 = t0 + np.linalg.norm(b - a) ** 0.5
        t2 = t1 + np.linalg.norm(c - b) ** 0.5
        t3 = t2 + np.linalg.norm(d - c) ** 0.5
        n = max(2, int(np.linalg.norm(c - b) / step))
        t = np.linspace(t1, t2, n, endpoint=False)[:, None]
        A1 = (t1 - t) / (t1 - t0) * a + (t - t0) / (t1 - t0) * b
        A2 = (t2 - t) / (t2 - t1) * b + (t - t1) / (t2 - t1) * c
        A3 = (t3 - t) / (t3 - t2) * c + (t - t2) / (t3 - t2) * d
        B1 = (t2 - t) / (t2 - t0) * A1 + (t - t0) / (t2 - t0) * A2
        B2 = (t3 - t) / (t3 - t1) * A2 + (t - t1) / (t3 - t1) * A3
        out.append((t2 - t) / (t2 - t1) * B1 + (t - t1) / (t2 - t1) * B2)
    out.append(p[-2][None] if not closed else out[0][:1])
    return np.vstack(out)


# ---------------------------------------------------------------- coast and river

COAST = [(-930, -330), (-900, -500), (-700, -690), (-520, -700), (-330, -740), (-120, -730), (40, -700), (230, -730), (420, -760),
         (640, -700), (830, -735), (1010, -560), (1040, -400), (980, -210), (1055, 0), (1020, 240), (920, 480), (740, 640),
         (560, 700), (430, 740), (330, 720), (250, 690), (130, 700), (10, 720), (-160, 690), (-280, 700), (-450, 740), (-680, 670),
         (-860, 500), (-930, 250), (-900, 60), (-880, -80), (-960, -210)]
RIVER = [(30, -900), (48, -740), (40, -600), (112, -430), (62, -250), (122, -60), (202, 120), (174, 305), (232, 480), (245, 640), (235, 900)]
coast = Polygon(spline(COAST, 8, True)).buffer(0)
river_line = LineString(spline(RIVER, 6))
_rc = np.asarray(river_line.coords)
_s = np.linspace(0, 1, len(_rc))
_w = 36 + 8 * np.sin(_s * 9) + 30 * np.clip((_s - 0.8) / 0.2, 0, 1) + 14 * np.clip((0.14 - _s) / 0.14, 0, 1)
river = unary_union([Point(p).buffer(w, 12) for p, w in zip(_rc, _w)]).simplify(0.4).buffer(6).buffer(-6)
land = coast.difference(river)

# ---------------------------------------------------------------- base terrain

gx = np.linspace(X0, X1, NX)
gz = np.linspace(Z0, Z1, NZ)
GX, GZ = np.meshgrid(gx, gz)


def mask(poly):
    return shapely.contains_xy(poly, GX.ravel(), GZ.ravel()).reshape(NZ, NX)


def noise(scale, seed):
    r = np.random.default_rng(seed)
    n = gaussian_filter(r.standard_normal((NZ, NX)), scale / RES, mode="reflect")
    return n / n.std()


def hill(cx, cz, h, sx, sz, rot=0.0):
    c, s = math.cos(rot), math.sin(rot)
    u = (GX - cx) * c + (GZ - cz) * s
    v = -(GX - cx) * s + (GZ - cz) * c
    return h * np.exp(-(u / sx) ** 2 / 2 - (v / sz) ** 2 / 2)


_in = mask(coast)
d_coast = np.where(_in, distance_transform_edt(_in), -distance_transform_edt(~_in)) * RES
RAIL_PTS = [(-760, 45), (-420, 112), (-60, 96), (330, 52), (620, 142), (905, 118)]
rail_raw = LineString(RAIL_PTS)


def base_terrain():
    t = np.clip(d_coast, 0, 400)
    h = 0.4 + 4.6 * (1 - np.exp(-t / 38.0)) + 0.008 * t
    h += hill(-400, -215, 17, 120, 95, 0.3)            # old town hill
    h += hill(-560, 330, 8, 130, 90)
    h += hill(690, -400, 74, 125, 105, 0.5)            # viewpoint
    h += hill(560, -520, 20, 130, 80)
    h += hill(880, -330, 18, 90, 110)
    h += hill(800, 330, 24, 130, 100, -0.4)
    h += hill(560, 330, 9, 150, 90)
    h += hill(470, -170, 12, 100, 90)
    h += (noise(70, 1) * 1.5 + noise(28, 2) * 0.35) * np.clip(d_coast / 120.0, 0, 1)
    # Keep the railway corridor low: the viaduct must clear the streets.
    d = shapely.distance(rail_raw, shapely.points(GX.ravel(), GZ.ravel())).reshape(NZ, NX)
    h = np.minimum(h, 6.6 + np.maximum(0.0, d - 40.0) * 0.09)
    out = d_coast < 0
    h[out] = np.maximum(0.4 + d_coast[out] * 0.055, -9.0)
    return gaussian_filter(h, 3)


T = base_terrain()


def sample(field, xz):
    xz = np.atleast_2d(xz)
    return map_coordinates(field, [(xz[:, 1] - Z0) / RES, (xz[:, 0] - X0) / RES], order=1, mode="nearest")


# ---------------------------------------------------------------- districts

def district(x, z):
    if river.buffer(4).contains(Point(x, z)):
        return "river"
    east = x > np.interp(z, _rc[:, 1], _rc[:, 0])
    if not east:
        if math.hypot(x + 150, z + 40) < 215 or (x > -190 and -250 < z < 130):
            return "downtown"
        if x < -560 and z < -230 or (x < -330 and z < -520):
            return "docks"
        if z > 430:
            return "seafront"
        if math.hypot(x + 400, z + 215) < 185:
            return "oldtown"
        if x < -520 and z > 120:
            return "estate"
        return "midtown"
    if math.hypot(x - 690, z + 400) < 210:
        return "hill"
    if x < 330 and z < 420:
        return "eastbank"
    return "suburb"


TARGET = {"downtown": 7600, "midtown": 9500, "docks": 26000, "seafront": 11000, "oldtown": 5600, "estate": 21000,
          "hill": 60000, "eastbank": 10500, "suburb": 15500, "river": 1e9}

# ---------------------------------------------------------------- graph


class Graph:
    def __init__(self):
        self.nodes = []        # (x, z)
        self.edges = []        # dict(a, b, line, cls, name, bridge)

    def node(self, p, tol=0.5):
        for i, q in enumerate(self.nodes):
            if abs(q[0] - p[0]) < tol and abs(q[1] - p[1]) < tol:
                return i
        self.nodes.append((float(p[0]), float(p[1])))
        return len(self.nodes) - 1

    def add(self, line, cls, name, bridge=False):
        c = np.asarray(line.coords)
        a, b = self.node(c[0]), self.node(c[-1])
        c[0], c[-1] = self.nodes[a], self.nodes[b]
        self.edges.append(dict(a=a, b=b, line=LineString(c), cls=cls, name=name, bridge=bridge))
        return len(self.edges) - 1

    def degree(self, n):
        return sum((e["a"] == n) + (e["b"] == n) for e in self.edges)

    def dirs(self, n):
        out = []
        for e in self.edges:
            for end, rev in ((e["a"], False), (e["b"], True)):
                if end == n:
                    q = e["line"].interpolate(e["line"].length - 14 if rev else 14)
                    out.append(math.atan2(q.y - self.nodes[n][1], q.x - self.nodes[n][0]))
        return out

    def split(self, k, s):
        """Cut edge k at distance s. Returns the node."""
        e = self.edges[k]
        L = e["line"].length
        p = e["line"].interpolate(s)
        one, two = substring(e["line"], 0, s), substring(e["line"], s, L)
        n = self.node((p.x, p.y))
        e2 = dict(e, a=n, line=two)
        e.update(b=n, line=one)
        self.edges.append(e2)
        return n


# Named points of the main roads.
P = dict(
    QN=(-28, -590), Q1=(46, -432), Q2=(-6, -262), Q3=(58, -52), Q4=(134, 134), Q5=(108, 312), Q6=(160, 478), Q7=(118, 610),
    E0=(118, -622), E1=(182, -440), E2=(132, -262), E3=(192, -74), E4=(272, 112), E5=(246, 300), E6=(318, 478), E7=(372, 640),
    N1=(-196, -205), N2=(-132, -388), S1=(-118, 150), S2=(-62, 335), S3=(-90, 480),
    H1=(-318, -8), H2=(-520, -62), H3=(-795, -28),
    I1=(-352, -405), I2=(-560, -318), I3=(-592, 190), I4=(-398, 335),
    W1=(-60, 628), W2=(-265, 612), W3=(-455, 650), W4=(-660, 575), W5=(-800, 420), W6=(-855, 210), W7=(-880, -240), W8=(-805, -470), W9=(-610, -610), W10=(-330, -655),
    A1=(330, -668), A2=(560, -618), A3=(800, -650), A4=(945, -480), A5=(905, -215), A6=(975, 15), A7=(940, 245), A8=(815, 470), A9=(585, 625),
    B1=(338, -372), B2=(352, -196), B3=(372, -36), B4=(405, 165), B5=(436, 335), B6=(430, 505),
    M1=(545, 25), M2=(732, -28), M3=(588, -168), M4=(632, 282), M5=(772, 335), M6=(765, -215),
    V1=(480, -455), V2=(600, -300), V3=(690, -395), V4=(790, -330),
)
ROUTES = [
    ("main", "Quayside", "QN Q1 Q2 Q3 Q4 Q5 Q6 Q7"),
    ("main", "Eastbank Road", "E0 E1 E2 E3 E4 E5 E6 E7"),
    ("main", "Marine Parade", "Q7 W1 W2 W3 W4 W5 W6"),
    ("main", "Dock Road", "W6 H3 W7 W8 W9 W10 QN"),
    ("main", "High Street", "H1 H2 H3"),
    ("main", "Northgate", "N1 N2 QN"),
    ("main", "Regent Street", "S1 S2 S3 W1"),
    ("main", "Ringway", "Q1 N2 I1 I2 H2 I3 I4 S2 Q5"),
    ("main", "Clifftop Drive", "E0 A1 A2 A3 A4 A5 A6 A7 A8 A9 E7"),
    ("main", "Kingsway", "E1 B1 B2 B3 B4 B5 B6 E7"),
    ("main", "Park Lane", "E3 B3 M1 M2 A6"),
    ("main", "Orchard Road", "E5 B5 M4 M5 A7"),
    ("street", "Blossom Hill", "B2 M3 M6 A5"),
    ("street", "Mill Lane", "M3 M1 M4 A9"),
    ("street", "Cherry Walk", "M6 M2 M5 A8"),
    ("lane", "Beacon Road", "A2 V1 B1"),
    ("street", "Westgate", "I3 W6"),
    ("street", "Harbour Street", "Q6 S3 I4"),
    ("street", "Castle Rise", "N1 I1"),
]
SWITCHBACK = [P["V1"], (548, -430), (612, -470), (672, -486), (700, -452), (640, -424), (596, -396), (640, -372), (708, -404), (742, -376), (722, -344), (690, -330)]
BRIDGES = [("Regret Bridge", "Q1", "E1"), ("Old Bridge", "Q3", "E3"), ("South Crossing", "Q5", "E5")]
CIRCUS = (-150, -42)
CIRCUS_R = 34.0

SIDE_NAMES = {
    "downtown": ["Bishop Street", "Exchange Row", "Fleece Lane", "Temple Street", "Guildhall Yard", "Queen Street", "Lombard Way", "Fortune Street", "Neon Row", "Duke Street", "Crown Passage", "Silver Street"],
    "midtown": ["Tanner Street", "Albion Road", "Cooper Street", "Hope Street", "Victoria Road", "Mill Road", "Station Road", "Percy Street", "Brewer Street", "Gladstone Road", "Alma Terrace", "Union Street", "Sidney Street", "Clarence Road"],
    "docks": ["Anchor Way", "Foundry Lane", "Rope Walk", "Cargo Road", "Chandler Street"],
    "seafront": ["Pier Street", "Sandy Lane", "Pavilion Road", "Shell Street", "Grand Parade", "Neptune Road", "Rock Street", "Bay View"],
    "oldtown": ["Castle Street", "Cutpurse Alley", "Friar's Gate", "Cobbler's Row", "Bell Lane", "Gallows Hill", "Shambles", "Abbey Road East"],
    "estate": ["Gasworks Road", "Attlee Close", "Concrete Avenue", "Bevan Way", "Tower Road"],
    "hill": ["Beacon Road"],
    "eastbank": ["Wharf Street", "Gallery Road", "Lock Street", "Factory Lane", "Eastgate", "Canal Street", "Weaver Street"],
    "suburb": ["Larch Drive", "Acacia Avenue", "Primrose Way", "Bluebell Close", "Laburnum Grove", "Privet Drive End", "Magnolia Crescent", "Hawthorn Rise", "Rowan Way", "Sycamore Avenue", "Elm Close", "Cedar Gardens",
               "Willow Bank", "Honeysuckle Road", "Lilac Crescent", "Maple Drive", "Juniper Lane", "Birch Grove", "Foxglove Way", "Heather Close"],
}
_used = {}


def side_name(d):
    k = _used.get(d, 0)
    _used[d] = k + 1
    names = SIDE_NAMES[d]
    return names[k % len(names)] if k < len(names) else "%s %s" % (["Upper", "Lower", "New"][(k // len(names) - 1) % 3], names[k % len(names)])


def build_graph():
    g = Graph()
    for cls, name, seq in ROUTES:
        keys = seq.split()
        pts = [P[k] for k in keys]
        full = spline(pts, 4.0)
        # Cut the spline at its named points.
        cut = [0]
        for p in pts[1:]:
            d = np.hypot(full[:, 0] - p[0], full[:, 1] - p[1])
            d[:cut[-1] + 1] = 1e9
            cut.append(int(d.argmin()))
        for a, b in zip(cut, cut[1:]):
            g.add(LineString(full[a:b + 1]), cls, name)
    g.add(LineString(spline(SWITCHBACK, 3.0)), "lane", "Beacon Road")
    # The circus: a ring road round a garden. Four main roads meet it.
    ring = [(CIRCUS[0] + CIRCUS_R * math.cos(a), CIRCUS[1] + CIRCUS_R * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 73)]
    arms = {"Q3": "Market Street", "N1": "Northgate", "H1": "High Street", "S1": "Regent Street"}
    angs = []
    for k, name in arms.items():
        a = math.atan2(P[k][1] - CIRCUS[1], P[k][0] - CIRCUS[0])
        s = (CIRCUS[0] + CIRCUS_R * math.cos(a), CIRCUS[1] + CIRCUS_R * math.sin(a))
        m = (CIRCUS[0] + (CIRCUS_R + 40) * math.cos(a), CIRCUS[1] + (CIRCUS_R + 40) * math.sin(a))
        g.add(LineString(spline([s, m, P[k]], 4.0)), "main", name)
        angs.append(a % (2 * math.pi))
    angs.sort()
    for i, a in enumerate(angs):
        b = angs[(i + 1) % 4] + (2 * math.pi if i == 3 else 0)
        n = max(6, int((b - a) * CIRCUS_R / 3))
        g.add(LineString([(CIRCUS[0] + CIRCUS_R * math.cos(t), CIRCUS[1] + CIRCUS_R * math.sin(t)) for t in np.linspace(a, b, n)]), "main", "The Circus")
    for name, a, b in BRIDGES:
        g.add(LineString([P[a], P[b]]), "main", name, bridge=True)
    grow(g)
    cul_de_sacs(g)
    return g


def nearest_edge(g, p):
    best, bk = 1e9, -1
    for k, e in enumerate(g.edges):
        if e["bridge"]:
            continue
        d = e["line"].distance(p)
        if d < best:
            best, bk = d, k
    return bk, best


def curve(p, dp, q, dq, wob=0.0):
    """Cubic Bezier that leaves p along dp and reaches q against dq."""
    p, q, dp, dq = map(np.asarray, (p, q, dp, dq))
    L = np.linalg.norm(q - p)
    c1, c2 = p + dp * L * 0.38, q + dq * L * 0.38
    side = np.array([-(q - p)[1], (q - p)[0]]) / L
    c1, c2 = c1 + side * wob * L, c2 + side * wob * L * 0.4
    t = np.linspace(0, 1, max(5, int(L / 4)))[:, None]
    return (1 - t) ** 3 * p + 3 * (1 - t) ** 2 * t * c1 + 3 * (1 - t) * t * t * c2 + t ** 3 * q


def grow(g):
    queue = [f for f in polygonize([e["line"] for e in g.edges if not e["bridge"]]) if f.area > 3000]
    circ = Point(CIRCUS).buffer(CIRCUS_R + 2)
    queue = [f for f in queue if not circ.contains(f) and f.intersection(river).area < 400]
    done = [f for f in queue if Point(SWITCHBACK[7]).within(f)]      # the hill keeps only its own road
    queue = [f for f in queue if f not in done]
    under = rail_raw.buffer(17)
    while queue:
        f = queue.pop()
        c = f.representative_point()
        d = district(c.x, c.y)
        if PARKS and any(Point(q).within(f) for q in PARKS) and f.area < 34000 or f.area < TARGET[d] * rng.uniform(1.25, 1.75):
            done.append(f)
            continue
        r = np.asarray(f.minimum_rotated_rectangle.exterior.coords)
        s0, s1 = r[1] - r[0], r[2] - r[1]
        if np.linalg.norm(s0) < np.linalg.norm(s1):
            s0, s1 = s1, s0
        ax = s0 / np.linalg.norm(s0)
        nrm = np.array([-ax[1], ax[0]])
        mid = r[:4].mean(0)
        L = np.linalg.norm(s0)
        W = np.linalg.norm(s1)
        best = None
        gap = {"downtown": 30, "oldtown": 24, "midtown": 32}.get(d, 40)
        for _ in range(70):
            o = mid + ax * rng.normal(0, 0.13) * L
            tilt = rng.normal(0, 0.16)
            n2 = nrm * math.cos(tilt) + ax * math.sin(tilt)
            ln = LineString([o - n2 * (W + 50), o + n2 * (W + 50)]).intersection(f)
            if ln.is_empty:
                continue
            if ln.geom_type != "LineString":
                ln = max(ln.geoms, key=lambda x: x.length)
            ends = []
            ok = True
            for pt, inward in ((ln.coords[0], n2), (ln.coords[-1], -n2)):
                k, _dd = nearest_edge(g, Point(pt))
                e = g.edges[k]
                s = e["line"].project(Point(pt))
                EL = e["line"].length
                if e["name"] == "The Circus":
                    ok = False
                    break
                if min(s, EL - s) < gap:
                    n = e["a"] if s < EL - s else e["b"]
                    if EL < gap * 2 and False:
                        ok = False
                        break
                    p = np.array(g.nodes[n])
                    if g.degree(n) >= 4 or np.hypot(*(p - np.array(CIRCUS))) < CIRCUS_R + 5:
                        ok = False
                        break
                    a0 = math.atan2(inward[1], inward[0])
                    diffs = [abs((a0 - a + math.pi) % (2 * math.pi) - math.pi) for a in g.dirs(n)]
                    if min(diffs) < 0.95:
                        ok = False
                        break
                    ends.append(("node", n, p, inward))
                else:
                    p = np.array(e["line"].interpolate(s).coords[0])
                    q0 = np.array(e["line"].interpolate(max(0, s - 4)).coords[0])
                    q1 = np.array(e["line"].interpolate(min(EL, s + 4)).coords[0])
                    tg = (q1 - q0) / np.linalg.norm(q1 - q0)
                    nn = np.array([-tg[1], tg[0]])
                    if nn @ inward < 0:
                        nn = -nn
                    ends.append(("edge", k, p, nn, s))
            if not ok or (ends[0][0] == ends[1][0] and ends[0][1] == ends[1][1]):
                continue
            cv = LineString(curve(ends[0][2], ends[0][3], ends[1][2], ends[1][3], rng.normal(0, 0.05 if d in ("downtown", "midtown") else 0.11)))
            if cv.length < 45:
                continue
            core = substring(cv, 14, cv.length - 14)
            if not f.contains(core) or core.distance(f.exterior) < 11:
                continue
            if cv.intersection(under).length > 62:
                continue
            q = substring(cv, 34, cv.length - 34)
            clear = q.distance(f.exterior) if cv.length > 80 else 30
            if clear < 24:
                continue
            parts = [x for x in polygonize(unary_union([f.exterior, cv.buffer(0) if False else cv]))]
            if len(parts) != 2:
                # The end points can miss the outline by rounding. Extend them a little.
                cc = np.asarray(cv.coords)
                e0 = cc[0] - (cc[1] - cc[0]) / np.linalg.norm(cc[1] - cc[0]) * 0.6
                e1 = cc[-1] + (cc[-1] - cc[-2]) / np.linalg.norm(cc[-1] - cc[-2]) * 0.6
                parts = [x for x in polygonize(unary_union([f.exterior, LineString(np.vstack([e0, cc, e1]))])) if x.area > 50]
                if len(parts) != 2:
                    continue
            bal = min(p.area for p in parts) / f.area
            if bal < 0.22:
                continue
            score = bal * 2 - cv.length / math.sqrt(f.area) * 0.5 + min(clear, 60) * 0.004 + rng.uniform(0, 0.25)
            if best is None or score > best[0]:
                best = (score, cv, ends, parts)
        if best is None:
            done.append(f)
            continue
        _s2, cv, ends, parts = best
        ids = []
        for en in ends:
            if en[0] == "node":
                ids.append(en[1])
            else:
                k, _x = nearest_edge(g, Point(en[2]))
                ids.append(g.split(k, g.edges[k]["line"].project(Point(en[2]))))
        cc = np.asarray(cv.coords)
        cc[0], cc[-1] = g.nodes[ids[0]], g.nodes[ids[1]]
        g.add(LineString(cc), "street" if d != "hill" else "lane", side_name(d))
        queue += parts
    g.blocks = done


def cul_de_sacs(g):
    under = rail_raw.buffer(24)
    lines = unary_union([e["line"] for e in g.edges])
    for f in sorted(g.blocks, key=lambda q: -q.area):
        c = f.representative_point()
        if district(c.x, c.y) != "suburb" or f.area < 17000 or any(Point(q).within(f) for q in PARKS):
            continue
        ctr = f.buffer(-45)
        if ctr.is_empty:
            continue
        t = np.array(ctr.representative_point().coords[0]) if ctr.geom_type == "Polygon" else np.array(max(ctr.geoms, key=lambda q: q.area).representative_point().coords[0])
        best = None
        for k, e in enumerate(g.edges):
            if e["bridge"] or e["line"].distance(f) > 1:
                continue
            for s in np.arange(38, e["line"].length - 38, 9):
                p = np.array(e["line"].interpolate(s).coords[0])
                q0 = np.array(e["line"].interpolate(s + 3).coords[0])
                tg = (q0 - p) / np.linalg.norm(q0 - p)
                nn = np.array([-tg[1], tg[0]])
                v = t - p
                L = np.linalg.norm(v)
                if L < 45 or L > 120:
                    continue
                if nn @ v < 0:
                    nn = -nn
                al = (nn @ v) / L
                if al > 0.8 and (best is None or al + L * 0.003 > best[0]):
                    best = (al + L * 0.003, k, s, p, nn, v / L)
        if best is None:
            continue
        _q, k, s, p, nn, dv = best
        bend = np.array([-dv[1], dv[0]]) * rng.choice([-1, 1]) * 0.35 + dv
        cv = LineString(curve(p, nn, t, -bend / np.linalg.norm(bend)))
        if substring(cv, 15, cv.length).distance(lines) < 12 or cv.intersects(under):
            continue
        g.split(k, s)
        g.add(cv, "street", side_name("suburb"))


PARKS = [(-250, 215), (520, -60), (840, 90), (330, 390), (-470, -330)]

if __name__ == "__main__":
    import sys, time
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    t = time.time()
    g = build_graph()
    print("nodes", len(g.nodes), "edges", len(g.edges), "km", sum(e["line"].length for e in g.edges) / 1000, "blocks", len(g.blocks), "s", time.time() - t)
    import collections
    print("degree", collections.Counter(g.degree(i) for i in range(len(g.nodes))), "short", [round(e["line"].length) for e in g.edges if e["line"].length < 40])
    x = [(i, j) for i, a in enumerate(g.edges) for j, b in enumerate(g.edges) if i < j and a["line"].crosses(b["line"])]
    print("crossings", [(g.edges[i]["name"], g.edges[j]["name"]) for i, j in x])
    fig, ax = plt.subplots(figsize=(18, 13.5))
    ax.imshow(np.where(T < 0, np.nan, T), extent=(X0, X1, Z1, Z0), cmap="terrain", vmin=-20, vmax=90)
    ax.contour(gx, gz, T, levels=np.arange(0, 90, 5), colors="k", linewidths=0.3, alpha=0.5)
    cols = {"downtown": "#8888ff", "midtown": "#cc9977", "docks": "#999955", "seafront": "#ffcc66", "oldtown": "#cc66aa", "estate": "#aa6655", "hill": "#66aa66", "eastbank": "#66bbbb", "suburb": "#88cc66", "river": "#0000ff"}
    for f in g.blocks:
        c = f.representative_point()
        ax.fill(*f.exterior.xy, color=cols[district(c.x, c.y)], alpha=0.45)
    ax.fill(*river.exterior.xy, color="#4477aa")
    for e in g.edges:
        ax.plot(*e["line"].xy, color="k" if e["cls"] == "main" else ("#333" if e["cls"] == "street" else "brown"), lw={"main": 4, "street": 2, "lane": 2}[e["cls"]])
    ax.plot(*rail_raw.xy, "r--", lw=2)
    ax.set_xlim(X0 + 100, X1 - 80); ax.set_ylim(Z1 - 100, Z0 + 100)
    plt.tight_layout(); plt.savefig(sys.argv[1], dpi=65)
