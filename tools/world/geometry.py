"""Stage 3: meshes and prop placement -> world/geo.bin and W["props"], W["signs"].

geo.bin: u32 header size, JSON header, zlib-free raw arrays compressed as one DEFLATE (zlib) block.
Surface record: [chunk, material, vertices, indices, collision 0/1, near-only 0/1]; arrays in order pos, normal, uv, uv2, color(f32x4), index(i32).
"""
import json, math, os, struct, zlib
import numpy as np
import shapely
import mapbox_earcut as earcut
from shapely import affinity
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union, substring
from scipy.spatial import cKDTree
import network as N
import layout as L
import bake as B
from layout import E, g, adj, road, pave, land, river, frontage, polys, hy
from network import district

rng = np.random.default_rng(9)
HERE = os.path.dirname(os.path.abspath(__file__))
FAC = {f["name"]: (i, f["bay"], f["floor"], f["roof"]) for i, f in enumerate(json.load(open(HERE + "/facades.json")))}
CH = 120.0
KERB = 0.1
WHITE = (1.0, 1.0, 1.0, 1.0)


class Surf:
    __slots__ = ("p", "n", "u", "v", "c", "i", "k")

    def __init__(self):
        self.p, self.n, self.u, self.v, self.c, self.i, self.k = [], [], [], [], [], [], 0


S = {}


def surf(x, z, mat, col=1, near=0):
    key = (int(math.floor(x / CH)), int(math.floor(z / CH)), mat, col, near)
    if key not in S:
        S[key] = Surf()
    return S[key]


def put(s, p, n, u, v, c, i):
    p = np.asarray(p, np.float32).reshape(-1, 3)
    m = len(p)
    s.p.append(p)
    s.n.append(np.broadcast_to(np.asarray(n, np.float32), (m, 3)))
    s.u.append(np.asarray(u, np.float32).reshape(-1, 2))
    s.v.append(np.broadcast_to(np.asarray(v, np.float32), (m, 2)))
    s.c.append(np.broadcast_to(np.asarray(c, np.float32), (m, 4)))
    s.i.append(np.asarray(i, np.int32) + s.k)
    s.k += m


QI = (0, 1, 2, 0, 2, 3)


def quad(mat, bl, tl, tr, br, uv0=(0, 0), uv1=None, c=WHITE, ex=(0, 0), col=1, near=0):
    """Corners seen from the front. Clockwise = Godot front face."""
    bl, tl, tr, br = map(lambda q: np.asarray(q, float), (bl, tl, tr, br))
    n = np.cross(br - bl, tl - bl)
    ln = np.linalg.norm(n)
    if ln < 1e-7:
        n = np.cross(tr - br, tl - br)
        ln = np.linalg.norm(n)
        if ln < 1e-7:
            return
    if uv1 is None:
        uv1 = (uv0[0] + np.linalg.norm(br - bl), uv0[1] + np.linalg.norm(tl - bl))
    m = (bl + tr) / 2
    put(surf(m[0], m[2], mat, col, near), [bl, tl, tr, br], n / ln, [(uv0[0], uv0[1]), (uv0[0], uv1[1]), (uv1[0], uv1[1]), (uv1[0], uv0[1])], ex, c, QI)


def tri(mat, a, b, c_, uv, c=WHITE, ex=(0, 0), col=1):
    a, b, c_ = map(lambda q: np.asarray(q, float), (a, b, c_))
    n = np.cross(c_ - a, b - a)
    n /= max(1e-9, np.linalg.norm(n))
    put(surf(a[0], a[2], mat, col), [a, b, c_], n, uv, ex, c, (0, 1, 2))


def obox(mat, centre, yaw, size, c=WHITE, ex=(0, 0), col=1, near=0, bottom=False, pitch=0.0, uvs=1.0):
    """Box. Local axes: x right, y up, +z front, turned by yaw."""
    cy, sy = math.cos(yaw), math.sin(yaw)
    ax, az, ay = np.array([cy, 0, -sy]), np.array([sy, 0, cy]), np.array([0, 1.0, 0])
    if pitch:
        cp, sp = math.cos(pitch), math.sin(pitch)
        ay, az = ay * cp + az * sp, az * cp - ay * sp
    o = np.asarray(centre, float)
    hx, hy_, hz = size[0] / 2, size[1] / 2, size[2] / 2
    P = lambda i, j, k: o + ax * hx * i + ay * hy_ * j + az * hz * k
    sides = [((-1, 1), (1, 1), size[0]), ((1, 1), (1, -1), size[2]), ((1, -1), (-1, -1), size[0]), ((-1, -1), (-1, 1), size[2])]
    for (i0, k0), (i1, k1), w in sides:
        quad(mat, P(i0, -1, k0), P(i0, 1, k0), P(i1, 1, k1), P(i1, -1, k1), (0, 0), (w * uvs, size[1] * uvs), c, ex, col, near)
    quad(mat, P(-1, 1, 1), P(-1, 1, -1), P(1, 1, -1), P(1, 1, 1), (0, 0), (size[0] * uvs, size[2] * uvs), c, ex, col, near)
    if bottom:
        quad(mat, P(-1, -1, -1), P(-1, -1, 1), P(1, -1, 1), P(1, -1, -1), (0, 0), (size[0] * uvs, size[2] * uvs), c, ex, col, near)


# ---------------------------------------------------------------- heights
_paved = road.union(pave).buffer(0.02)
shapely.prepare(_paved)
_lane_poly = unary_union([e["line"].buffer(e["half"] + 0.3) for e in E if e["cls"] == "lane"]).difference(pave.buffer(0.5))


def road_y(xz):
    d, i = L.tree.query(xz, k=6)
    w = 1.0 / np.maximum(d, 0.3) ** 4
    return (w * L.dense[:, 2][i]).sum(1) / w.sum(1)


def land_y(xz):
    """Terrain surface. Meets the pavement edge exactly."""
    y = N.sample(L.H, xz) + KERB
    d = shapely.distance(_paved, shapely.points(xz))
    near = d < 1.4
    if near.any():
        t = np.clip(d[near] / 1.4, 0, 1)
        y[near] = (road_y(xz[near]) + KERB) * (1 - t) + y[near] * t
    dl = shapely.distance(_lane_poly, shapely.points(xz))
    k = dl < 1.6
    y[k] -= KERB * 1.15 * (1 - dl[k] / 1.6)
    return y


# ---------------------------------------------------------------- ground
def normals_grid(xz):
    e = 1.5
    hx = N.sample(L.H, xz + [e, 0]) - N.sample(L.H, xz - [e, 0])
    hz = N.sample(L.H, xz + [0, e]) - N.sample(L.H, xz - [0, e])
    n = np.column_stack([-hx, np.full(len(xz), 2 * e), -hz])
    return n / np.linalg.norm(n, axis=1)[:, None]


def ground(poly, mat, yfun, tile=8.0, colour=None, col=1, lift=0.0, flat_n=False, near=0):
    """Cuts a polygon in tiles and triangulates each piece."""
    for q in polys(poly):
        shapely.prepare(q)
        x0, z0, x1, z1 = q.bounds
        xs = np.arange(math.floor(x0 / tile), math.ceil(x1 / tile)) * tile
        zs = np.arange(math.floor(z0 / tile), math.ceil(z1 / tile)) * tile
        XX, ZZ = np.meshgrid(xs, zs)
        bx = shapely.box(XX.ravel(), ZZ.ravel(), XX.ravel() + tile, ZZ.ravel() + tile)
        full = shapely.contains_properly(q, bx)
        part = shapely.intersects(q, bx) & ~full
        pieces = [(b, True) for b in bx[full]] + [(p, False) for b in shapely.intersection(q, bx[part]) for p in polys(b) if p.area > 0.004]
        by = {}
        for p, sq in pieces:
            c = p.bounds
            k = (int(math.floor((c[0] + c[2]) / 2 / CH)), int(math.floor((c[1] + c[3]) / 2 / CH)))
            by.setdefault(k, []).append(p)
        for k, ps in by.items():
            V, I, m = [], [], 0
            for p in ps:
                rings = [np.asarray(p.exterior.coords)[:-1]] + [np.asarray(r.coords)[:-1] for r in p.interiors]
                v = np.vstack(rings)
                t = earcut.triangulate_float64(v, np.cumsum([len(r) for r in rings]).astype(np.uint32)).reshape(-1, 3)
                if len(t) == 0:
                    continue
                a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
                ar = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
                t = np.where((ar < 0)[:, None], t[:, [0, 2, 1]], t)      # up side is clockwise in x,z
                V.append(v)
                I.append(t + m)
                m += len(v)
            if not V:
                continue
            V, I = np.vstack(V), np.vstack(I)
            y = yfun(V) + lift
            p3 = np.column_stack([V[:, 0], y, V[:, 1]])
            n = np.tile([0.0, 1.0, 0.0], (len(V), 1)) if flat_n else normals_grid(V)
            cc = np.tile(WHITE, (len(V), 1)) if colour is None else colour(V, y)
            put(surf((k[0] + 0.5) * CH, (k[1] + 0.5) * CH, mat, col, near), p3, n, V, (0, 0), cc, I.ravel())


strips = []


def sweep(e, s0, s1, off0, off1, mat, ex, lift=0.0, col=1, uv_along=0.0, step=3.0, c=WHITE):
    n = max(1, int(math.ceil((s1 - s0) / step)))
    ss = np.linspace(s0, s1, n + 1)
    pts = np.array([e["line"].interpolate(s).coords[0] for s in ss])
    d = np.array([B.edge_dir(e, s) for s in ss])
    left = np.column_stack([d[:, 1], -d[:, 0]])
    a, b = pts + left * off0, pts + left * off1           # off0 = left border, off1 = right border
    y = road_y(np.vstack([a, b])) + lift if not e["bridge"] else None
    ya, yb = y[:n + 1], y[n + 1:]
    for k in range(n):
        quad(mat, (a[k][0], ya[k], a[k][1]), (a[k + 1][0], ya[k + 1], a[k + 1][1]), (b[k + 1][0], yb[k + 1], b[k + 1][1]), (b[k][0], yb[k], b[k][1]),
             (-off0, ss[k] + uv_along), (-off1, ss[k + 1] + uv_along), c, ex, col)
    return Polygon(np.vstack([a, b[::-1]]))


CLS = {"street": 0, "main": 1, "lane": 2}
for e in E:
    if e["bridge"]:
        continue
    t0, t1 = e["trim"]
    if e["dead"]:
        if g.degree(e["a"]) == 1: t0 = 9.6
        if g.degree(e["b"]) == 1: t1 = 9.6
    if e["name"] == "The Circus":
        t0 = t1 = 8.0
    e["strip"] = (t0, e["len"] - t1)
    if e["len"] - t0 - t1 > 1.0:
        strips.append(sweep(e, t0, e["len"] - t1, e["half"], -e["half"], "road", (e["half"], CLS[e["cls"]])))
strip_u = unary_union(strips)
junction = road.difference(strip_u.buffer(0.004)).buffer(-0.02).buffer(0.03)
ground(junction, "asphalt", road_y, 6.0)
ground(pave, "paving", lambda v: road_y(v) + KERB, 6.0)
print("ground: roads ok")
# Kerbs: a stone edge where the road meets the pavement.
pv = pave.buffer(0.15)
shapely.prepare(pv)
for q in polys(road):
    for ring in [q.exterior] + list(q.interiors):
        c = np.asarray(LineString(ring.coords).segmentize(3.0).coords)
        ccw = ring.is_ccw
        mid = (c[:-1] + c[1:]) / 2
        ok = shapely.contains_xy(pv, mid[:, 0], mid[:, 1])
        y = road_y(c)
        if (ring is q.exterior) != ccw:
            c, y, ok = c[::-1], y[::-1], ok[::-1]
        # Road interior is now on the left of the walk direction in x,z axes.
        for k in range(len(c) - 1):
            if not ok[k]:
                continue
            a, b = c[k], c[k + 1]
            d = b - a
            ln = np.linalg.norm(d)
            if ln < 0.02:
                continue
            o = np.array([d[1], -d[0]]) / ln * 0.17
            A, Bb = (a[0], y[k] - 0.03, a[1]), (b[0], y[k + 1] - 0.03, b[1])
            At, Bt = (a[0], y[k] + KERB + 0.012, a[1]), (b[0], y[k + 1] + KERB + 0.012, b[1])
            quad("concrete", Bb, Bt, At, A, c=(1.25, 1.22, 1.15, 1), col=0)
            quad("concrete", Bt, (b[0] + o[0], Bt[1], b[1] + o[1]), (a[0] + o[0], At[1], a[1] + o[1]), At, c=(1.25, 1.22, 1.15, 1), col=0)
# Zebra crossings at the signals.
for l in L.lights:
    for k in adj[l]:
        e = E[k]
        if e["bridge"]:
            continue
        s0, s1 = e["strip"]
        if s1 - s0 < 14:
            continue
        a, b = (s0 + 0.6, s0 + 3.4) if e["a"] == l else (s1 - 3.4, s1 - 0.6)
        sweep(e, a, b, e["half"] - 0.2, -e["half"] + 0.2, "zebra", (0, 0), lift=0.014, col=0)

# ---------------------------------------------------------------- landmarks and pads
lm_path = HERE + "/landmarks.json"
marks = json.load(open(lm_path)) if os.path.exists(lm_path) else []


def rect(x, z, yaw, w, d):
    cy, sy = math.cos(yaw), math.sin(yaw)
    return Polygon([(x + cy * a * w / 2 + sy * b * d / 2, z - sy * a * w / 2 + cy * b * d / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])


lm_zone = unary_union([rect(m["x"], m["z"], m["yaw"], m["w"], m["d"]) for m in marks] + [Point(0, 0).buffer(0.01)])
taken = unary_union([lm_zone.buffer(1.5), L.rail_zone, unary_union(L.reserved).buffer(1.0)])
shapely.prepare(taken)

# ---------------------------------------------------------------- terrain
bank = river.buffer(0.0)
all_faces = unary_union([f for f in L.faces])
yard = {}
for d, q in L.yards:
    yard.setdefault({"downtown": "asphalt", "midtown": "concrete", "oldtown": "setts", "seafront": "concrete", "eastbank": "asphalt", "docks": "asphalt", "estate": "terrain"}[d], []).append(q)
body = land.buffer(0).union(coast_ext := N.coast.buffer(70).difference(river)).difference(road).difference(pave)
# These buildings bring their own floor slab. The coarse terrain must not come through it.
body = body.difference(unary_union([rect(q["x"], q["z"], q["yaw"], q["w"] - 0.1, q["d"] - 0.1) for q in L.places]
                                   + [rect(m["x"], m["z"], m["yaw"], m["w"] - 0.3, m["d"] - 0.3) for m in marks if m.get("cut")]))
hard = {}
used = Point(0, 0).buffer(0.01)
city_blocks = {d: unary_union([f for q, f in L.zones if q == d]) for d in set(q for q, _ in L.zones)}
for d, mat in (("downtown", "paving"), ("midtown", "concrete"), ("oldtown", "setts"), ("seafront", "concrete"), ("eastbank", "asphalt"), ("docks", "asphalt")):
    if d in city_blocks:
        hard[mat] = unary_union([hard.get(mat, used), city_blocks[d].difference(road).difference(pave).intersection(body)])
circ = Point(N.CIRCUS).buffer(N.CIRCUS_R - 9.6)
foot = unary_union([b["poly"].buffer(-0.6) for b in L.buildings])     # no ground below buildings
soft = body.difference(unary_union(list(hard.values()))).buffer(0)
river_edge = river.buffer(0.05)


def weights(v, y):
    dc = N.sample(N.d_coast, v)
    n = normals_grid(v)
    slope = 1 - n[:, 1]
    c = np.zeros((len(v), 4), np.float32)
    sw = (v[:, 0] < 215) & (v[:, 1] > 330)
    c[:, 0] = np.where(sw, np.clip((105 - dc) / 14, 0, 1) * np.clip((7.0 - y) / 0.8, 0, 1), np.clip((52 - dc) / 14, 0, 1) * np.clip((4.6 - y) / 1.2, 0, 1))
    c[:, 2] = np.clip((slope - 0.09) / 0.08, 0, 1) * (1 - c[:, 0])
    f = np.sin(v[:, 0] * 0.05) * np.sin(v[:, 1] * 0.043 + 1.3)
    c[:, 1] = np.clip(f * 1.4 - 0.55, 0, 0.6) * (1 - c[:, 0])
    c[:, 3] = 1
    return c


for mat, p in hard.items():
    ground(p.difference(foot), mat, land_y, 8.0)
soft = soft.difference(foot)
sub_zone = unary_union([f for d, f in L.zones if d in ("suburb", "park", "estate")]).buffer(0.01)
ground(soft.intersection(sub_zone), "terrain", land_y, 4.0, weights)
ground(soft.difference(sub_zone), "terrain", land_y, 8.0, weights)
print("ground: terrain ok")
# River walls.
for q in polys(river):
    c = np.asarray(LineString(q.exterior.coords).segmentize(6.0).coords)
    if q.exterior.is_ccw:
        c = c[::-1]
    y = land_y(c)
    cum = 0.0
    for k in range(len(c) - 1):
        a, b = c[k], c[k + 1]
        ln = np.linalg.norm(b - a)
        if N.sample(N.d_coast, [(a + b) / 2])[0] > -60:
            quad("stone", (a[0], -6, a[1]), (a[0], y[k], a[1]), (b[0], y[k + 1], b[1]), (b[0], -6, b[1]), (cum, -6), (cum + ln, max(y[k], y[k + 1])), (0.75, 0.75, 0.72, 1))
        cum += ln
print("ground: river ok")

# ---------------------------------------------------------------- buildings
props = {}


def prop(name, x, y, z, yaw=0.0, scale=1.0):
    props.setdefault(name, []).append((round(float(x), 2), round(float(y), 2), round(float(z), 2), round(float(yaw), 3), round(float(scale), 2)))


signs = []
TINT = {"georgian": [(1, .97, .92), (.92, .9, .86), (1, 1, 1)], "victorian_red": [(1, 1, 1), (.9, .82, .78), (1.05, .95, .9)], "victorian_yellow": [(1, 1, 1), (.9, .88, .8)], "council": [(1, 1, 1), (.9, .92, .95)],
        "deco_hotel": [(1, .82, .86), (.8, 1, .95), (1, .96, .78), (.82, .9, 1.05), (1.05, 1.02, .98)], "stucco_terrace": [(1.05, .95, .8), (.85, .95, 1), (1, .85, .8), (.9, 1, .85), (1.05, 1.05, 1.02), (.95, .85, 1)],
        "tudor": [(1, 1, 1), (.95, .9, .82)]}
PICK = {"downtown": ["stone_bank", "tiled_office", "brutalist", "georgian", "glass_curtain", "mirror_office"], "midtown": ["victorian_red", "victorian_red", "victorian_yellow", "georgian", "stucco_terrace"],
        "oldtown": ["georgian", "tudor", "victorian_red", "victorian_yellow", "tudor"], "seafront": ["deco_hotel", "stucco_terrace", "deco_hotel"], "eastbank": ["warehouse_loft", "warehouse_loft", "victorian_red", "tiled_office"], "estate": ["council", "brutalist"], "docks": ["warehouse_loft"]}
SHOP = {"downtown": 0.9, "midtown": 0.5, "oldtown": 0.65, "seafront": 0.55, "eastbank": 0.4, "estate": 0.25}
ROOFMAT = {"slate": "roof_slate", "tile": "roof_tile"}
HOTELS = ["HOTEL PARADISO", "THE GRAND", "SEA VIEW", "RIVIERA", "HOTEL MIRAGE", "OCEAN DRIVE", "THE MARLIN", "BELLA VISTA", "THE FLAMINGO", "CASA NOVA", "BLUE LAGOON", "SUNSET INN"]
NEONS = ["CASINO", "KARAOKE", "BAR", "CLUB 99", "NOODLES", "PIZZA", "TATTOO", "POOL", "24H", "CURRY", "COCKTAILS", "GIRLS NIGHT", "SHOTS £1", "LATE BAR", "VAPES", "BINGO"]
NCOL = [(1, .12, .45), (.1, .8, 1), (1, .55, .1), (.35, 1, .35), (.7, .25, 1), (1, .15, .1)]
pave_near = pave.buffer(1.3)
shapely.prepare(pave_near)


def wall_runs(ring):
    """Outline of a building as runs of nearly straight walls. ring: ccw in (x, z) numbers."""
    c = np.asarray(ring)[:-1]
    m = len(c)
    d = np.roll(c, -1, 0) - c
    a = np.arctan2(d[:, 1], d[:, 0])
    turn = np.abs((a - np.roll(a, 1) + math.pi) % (2 * math.pi) - math.pi)
    st = [k for k in range(m) if turn[k] > 0.4] or [0]
    runs = []
    for k, s in enumerate(st):
        e_ = st[(k + 1) % len(st)]
        n = (e_ - s) % m or m
        runs.append([c[(s + j) % m] for j in range(n + 1)])
    return runs


def wall_band(run, y0, y1, mat, u_scale, v0, v1, tint, ex, out=0.0, col=1):
    """Vertical band along a run. u = metres * u_scale. The outside is right of the run (ccw outline)."""
    cum = 0.0
    for a, b in zip(run, run[1:]):
        ln = float(np.linalg.norm(b - a))
        if ln < 0.01:
            continue
        o = np.array([(b - a)[1], -(b - a)[0]]) / ln * out
        p, q = a + o, b + o
        # Seen from outside, b is on the left.
        quad(mat, (q[0], y0, q[1]), (q[0], y1, q[1]), (p[0], y1, p[1]), (p[0], y0, p[1]), (-(cum + ln) * u_scale, v0), (-cum * u_scale, v1), tint, ex, col)
        cum += ln


def ledge(run, y, h, out, mat, tint):
    wall_band(run, y, y + h, mat, 1.0, 0, h, tint, (0, 0), out, 0)
    for a, b in zip(run, run[1:]):
        ln = float(np.linalg.norm(b - a))
        if ln < 0.01:
            continue
        o = np.array([(b - a)[1], -(b - a)[0]]) / ln * out
        A, Bq = (a[0], 0, a[1]), (b[0], 0, b[1])
        for yy, up in ((y + h, True), (y, False)):
            p = [(b[0] + o[0], yy, b[1] + o[1]), (b[0], yy, b[1]), (a[0], yy, a[1]), (a[0] + o[0], yy, a[1] + o[1])]
            if up:
                quad(mat, *p, c=tint, col=0)
            else:
                quad(mat, p[3], p[2], p[1], p[0], c=tint, col=0)


def flat_poly(poly, y, mat, tint, col=1):
    for q in polys(poly):
        v = np.asarray(q.exterior.coords)[:-1]
        t = earcut.triangulate_float64(v, np.array([len(v)], np.uint32)).reshape(-1, 3)
        if len(t) == 0:
            continue
        a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
        ar = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
        t = np.where((ar < 0)[:, None], t[:, [0, 2, 1]], t)
        m = v.mean(0)
        put(surf(m[0], m[1], mat, col), np.column_stack([v[:, 0], np.full(len(v), y), v[:, 1]]), (0, 1, 0), v, (0, 0), tint, t.ravel())


def one_building(b):
    poly = shapely.geometry.polygon.orient(b["poly"], 1.0)
    ring = np.asarray(poly.exterior.coords)
    runs = wall_runs(ring)
    ys = land_y(ring[:-1])
    street = []
    for r in runs:
        m = LineString(r).interpolate(0.5, normalized=True)
        street.append(LineString(r).length > 3.5 and shapely.contains_xy(pave_near, m.x, m.y))
    levels = []                       # each street front has its own ground level
    for r, st_ in zip(runs, street):
        fy = land_y(np.array([LineString(r).interpolate(t, normalized=True).coords[0] for t in np.linspace(0, 1, 7)]))
        levels.append(float(min(fy.mean() + 0.1, fy.min() + 0.8)) if st_ else None)
    known = [v for v in levels if v is not None]
    gl = max(known) if known else float(np.median(ys))
    levels = [gl if v is None else v for v in levels]
    base = float(min(ys.min(), gl)) - 0.8
    d = b["dist"]
    st = b["style"]
    if st == "auto":
        st = PICK[d][int(rng.integers(len(PICK[d])))]
    elif st == "tower":
        st = ["glass_curtain", "mirror_office", "tiled_office", "brutalist"][int(rng.integers(4))]
    elif st == "warehouse":
        st = "warehouse_loft"
    idx, bay, fh, _r = FAC[st]
    tint = TINT.get(st, [(1, 1, 1)])
    t = np.array(tint[int(rng.integers(len(tint)))]) * rng.uniform(0.86, 1.06)
    t4 = (*t, 1.0)
    ex = (b["seed"], idx)
    blank = (b["seed"], FAC["blank_brick"][0])
    floors = b["h"] if b["kind"] == "terrace" else max(2, round(b["h"] / fh))
    has_shop = b["kind"] == "terrace" and any(street) and rng.random() < SHOP.get(d, 0)
    gh = 3.8 if has_shop else fh
    top = gl + gh + (floors - 1) * fh
    if b["kind"] == "shed":
        top = gl + b["h"]
    stone = (0.85, 0.83, 0.78, 1)
    wall_total = [LineString(r).length for r in runs]
    for r, s, ln, gr in zip(runs, street, wall_total, levels):
        wall_band(r, base, gr, "stone" if d != "estate" else "concrete_wall", 1.0, base - gr, 0, (0.7, 0.7, 0.68, 1), (0, 0))
        if gl - gr > 0.02 and b["kind"] != "shed":        # fill between the shop level and the first floor
            wall_band(r, gr + gh, gl + gh, "stone", 1.0, 0, gl - gr, t4, (0, 0))
        nb = max(1, round(ln / bay))
        us = nb / ln
        party = not s and b["kind"] == "terrace" and ln > 6 and any(LineString(r).interpolate(0.5, normalized=True).distance(o["poly"]) < 0.3 for o in near_b(b))
        if b["kind"] == "shed":
            wall_band(r, gr, top, "corrugated", 1.0, 0, top - gr, t4, (0, 0))
            continue
        if has_shop and s:
            ns = max(1, round(ln / 6.0))
            wall_band(r, gr, gr + gh, "shop", ns / ln, 0, 1, WHITE, (b["seed"], 0))
            ledge(r, gr + gh - 0.05, 0.22, 0.28, "stone", stone)
        else:
            wall_band(r, gr, gr + gh, "facade", us, 0, 1, t4, blank if party else ex)
        if floors > 1:
            wall_band(r, gl + gh, top, "facade", us, 1, floors, t4, blank if party else ex)
        if s and b["kind"] != "slab" and st not in ("glass_curtain", "mirror_office"):
            ledge(r, top - 0.35, 0.4, 0.34, "stone", stone)
            if st in ("georgian", "stucco_terrace", "deco_hotel") and floors > 2:
                ledge(r, gl + gh + fh * (floors - 2) - 0.1, 0.16, 0.14, "stone", stone)
    # Occluder: a slightly smaller prism.
    for q in polys(poly.simplify(0.8).buffer(-0.5, join_style="mitre").simplify(0.5)):
        r = np.asarray(shapely.geometry.polygon.orient(q, 1.0).exterior.coords)
        wall_band(list(r), gl, top - 0.3, "occluder", 1.0, 0, 1, WHITE, (0, 0), col=0)
        flat_poly(q, top - 0.3, "occluder", WHITE, col=0)
    # Roof.
    simple = poly.simplify(0.9)
    pitched = b["roof"] == "slate" or st == "tudor"
    if b["kind"] == "shed":
        gable(poly, top, 0.2, "corrugated", "corrugated", (0.6, 0.62, 0.65, 1), t4)
        return
    if pitched and len(simple.exterior.coords) == 5 and any(street) and simple.area < 420 and abs(simple.area - poly.area) < poly.area * 0.06:
        fr = runs[street.index(True)]
        gable(poly, top, 0.42, ROOFMAT.get(FAC[st][3], "roof_slate"), "brick_red", (1, 1, 1, 1), (0.8, 0.8, 0.8, 1), along=fr[-1] - fr[0])
        c = poly.centroid
        v = fr[-1] - fr[0]
        v = v / np.linalg.norm(v)
        w = np.linalg.norm(fr[-1] - fr[0]) / 2 - 0.5
        dp = math.sqrt(poly.area) * 0.5
        rise = b.get("rise", 2.4)
        prop("chimney", c.x + v[0] * w, top + rise - 0.9, c.y + v[1] * w, math.atan2(-v[1], v[0]))
        return
    ph = 0.8
    inner = poly.buffer(-0.28, join_style="mitre")
    wm = "concrete_wall" if st in ("council", "brutalist", "glass_curtain", "mirror_office", "tiled_office", "deco_hotel", "stucco_terrace") else "brick_red"
    for r in runs:
        wall_band(r, top, top + ph, wm, 1.0, 0, ph, t4, (0, 0))
    cop = poly.difference(inner)
    for q in polys(cop):
        rings = [np.asarray(q.exterior.coords)[:-1]] + [np.asarray(i.coords)[:-1] for i in q.interiors]
        v = np.vstack(rings)
        tt = earcut.triangulate_float64(v, np.cumsum([len(k) for k in rings]).astype(np.uint32)).reshape(-1, 3)
        a, bb, c = v[tt[:, 0]], v[tt[:, 1]], v[tt[:, 2]]
        ar = (bb[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (bb[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
        tt = np.where((ar < 0)[:, None], tt[:, [0, 2, 1]], tt)
        put(surf(v[0][0], v[0][1], "stone", 0), np.column_stack([v[:, 0], np.full(len(v), top + ph), v[:, 1]]), (0, 1, 0), v, (0, 0), stone, tt.ravel())
    flat_poly(inner, top + 0.12, "roof_flat", (0.9, 0.9, 0.9, 1))
    for q in polys(inner):
        for r in wall_runs(np.asarray(shapely.geometry.polygon.orient(q, 1.0).exterior.coords)):
            wall_band(r[::-1], top + 0.12, top + ph, wm, 1.0, 0, ph, t4, (0, 0), col=0)
        core = q.buffer(-1.8)
        if core.is_empty:
            continue
        for _ in range(min(6, 1 + int(q.area / 90))):
            bx = core.bounds
            p = Point(rng.uniform(bx[0], bx[2]), rng.uniform(bx[1], bx[3]))
            if core.contains(p):
                nm = ["ac_unit", "vent", "ac_unit", "antenna", "skylight", "water_tank", "roof_door"][int(rng.integers(7))]
                prop(nm, p.x, top + 0.12, p.y, rng.integers(4) * math.pi / 2 + math.atan2(*(runs[0][-1] - runs[0][0])))
    # Neon.
    if any(street) and d in ("downtown", "seafront", "eastbank", "oldtown") and b["kind"] == "terrace":
        r = np.array(runs[street.index(True)])
        ls = LineString(r)
        if ls.length > 9 and rng.random() < {"downtown": 0.5, "seafront": 0.7, "eastbank": 0.2, "oldtown": 0.2}[d]:
            p, q = ls.interpolate(0.5, normalized=True), ls.interpolate(0.52, normalized=True)
            v = np.array([q.x - p.x, q.y - p.y]); v /= np.linalg.norm(v)
            o = np.array([v[1], -v[0]])
            yaw = math.atan2(o[0], o[1])
            c = NCOL[int(rng.integers(len(NCOL)))]
            if d == "seafront" and floors > 2:
                nm = HOTELS[int(rng.integers(len(HOTELS)))]
                sz = min(1.7, ls.length * 0.9 / (len(nm) * 0.62))
                signs.append([nm, round(p.x + o[0] * 0.5, 2), round(top + ph + sz * 0.55, 2), round(p.y + o[1] * 0.5, 2), round(yaw, 3), round(sz, 2), c, 0])
            else:
                nm = NEONS[int(rng.integers(len(NEONS)))]
                k = ls.interpolate(1.2)
                signs.append([nm, round(k.x + o[0] * 0.95, 2), round(gl + 4.6 + len(nm) * 0.33, 2), round(k.y + o[1] * 0.95, 2), round(yaw + math.pi / 2, 3), 0.62, c, 1])


def gable(poly, y, over, mat, wall_mat, tint, wall_tint, along=None):
    """Pitched roof on a four-sided outline. The ridge runs along `along`."""
    c = np.asarray(poly.simplify(0.9).exterior.coords)[:-1]
    if len(c) != 4:
        c = np.asarray(poly.minimum_rotated_rectangle.exterior.coords)[:-1]
        c = np.asarray(shapely.geometry.polygon.orient(Polygon(c), 1.0).exterior.coords)[:-1]
    if along is None:
        along = c[1] - c[0] if np.linalg.norm(c[1] - c[0]) > np.linalg.norm(c[2] - c[1]) else c[2] - c[1]
    al = along / np.linalg.norm(along)
    e0 = (c[1] - c[0]) / max(1e-6, np.linalg.norm(c[1] - c[0]))
    if abs(e0 @ al) < 0.7:
        c = np.roll(c, -1, 0)
    a, b, p, q = c          # a->b and p->q run along the ridge. Outline is ccw in numbers.
    m0, m1 = (a + q) / 2, (b + p) / 2
    half = (np.linalg.norm(a - q) + np.linalg.norm(b - p)) / 4
    rise = min(half * 0.72, 3.6)
    for s0, s1 in ((a, b), (p, q)):
        r0, r1 = (m0, m1) if s0 is a else (m1, m0)
        u0 = (s0 - r0) / np.linalg.norm(s0 - r0)
        u1 = (s1 - r1) / np.linalg.norm(s1 - r1)
        o0, o1 = s0 + u0 * over, s1 + u1 * over
        dr = rise * over / half
        # Outside of a ccw outline is on the right of s0->s1; seen from there s1 is on the left.
        quad(mat, (o1[0], y - dr, o1[1]), (r1[0], y + rise, r1[1]), (r0[0], y + rise, r0[1]), (o0[0], y - dr, o0[1]), (0, 0), (np.linalg.norm(s1 - s0), math.hypot(half, rise)), tint)
        quad("wood", (o0[0], y - dr - 0.02, o0[1]), (r0[0], y + rise - 0.02, r0[1]), (r1[0], y + rise - 0.02, r1[1]), (o1[0], y - dr - 0.02, o1[1]), c=(0.5, 0.5, 0.5, 1), col=0)
    for s0, s1, r in ((b, p, m1), (q, a, m0)):
        w = np.linalg.norm(s1 - s0)
        tri(wall_mat, (s1[0], y, s1[1]), (r[0], y + rise, r[1]), (s0[0], y, s0[1]), [(0, 0), (w / 2, rise), (w, 0)], wall_tint)
    return rise


btree = shapely.STRtree([b["poly"] for b in L.buildings])


def near_b(b):
    return [L.buildings[i] for i in btree.query(b["poly"].buffer(0.4)) if L.buildings[i] is not b]


for b in L.buildings:
    one_building(b)
print("buildings ok, signs", len(signs))

# ---------------------------------------------------------------- houses
DOORS = [(0.5, 0.08, 0.08), (0.06, 0.18, 0.4), (0.08, 0.3, 0.14), (0.12, 0.12, 0.13), (0.55, 0.42, 0.08), (0.35, 0.1, 0.35), (0.7, 0.7, 0.68)]


def house(h):
    x, z, y, yaw = h["x"], h["z"], h["y"], h["yaw"]
    cy, sy = math.cos(yaw), math.sin(yaw)
    W = lambda lx, ly, lz: (x + cy * lx + sy * lz, y + ly, z - sy * lx + cy * lz)
    white = rng.random() < 0.35
    idx, bay, fh, _r = FAC["suburb_render" if white else "suburb_brick"]
    t = np.array([(1, 1, 1), (.92, .86, .8), (1.05, 1, .92), (.85, .9, .95)][int(rng.integers(4))]) * rng.uniform(0.88, 1.05)
    t4 = (*t, 1.0)
    ex = (int(rng.integers(999)), idx)
    bw, bd, wh = 9.9, 8.0, 5.6

    def wall(l0, l1, y0, y1, u0, u1, v0, v1, e_=ex):
        quad("facade", W(l0[0], y0, l0[1]), W(l0[0], y1, l0[1]), W(l1[0], y1, l1[1]), W(l1[0], y0, l1[1]), (u0, v0), (u1, v1), t4, e_)
    for l0, l1, n in (((-bw / 2, bd / 2), (bw / 2, bd / 2), 3), ((bw / 2, bd / 2), (bw / 2, -bd / 2), 2), ((bw / 2, -bd / 2), (-bw / 2, -bd / 2), 3), ((-bw / 2, -bd / 2), (-bw / 2, bd / 2), 2)):
        side = n == 2
        wall(l0, l1, 0.0, wh, 0, n, 1, 3, (ex[0], FAC["blank_brick"][0]) if side and not white else ex)
        quad("brick_dark", W(l0[0], -1.5, l0[1]), W(l0[0], 0.0, l0[1]), W(l1[0], 0.0, l1[1]), W(l1[0], -1.5, l1[1]), c=(0.8, 0.8, 0.8, 1))
    c = [W(lx, 0, lz) for lx, lz in ((-4.6, 3.7), (4.6, 3.7), (4.6, -3.7), (-4.6, -3.7), (-4.6, 3.7))]
    wall_band([np.array([q[0], q[2]]) for q in c], y, y + 5.4, "occluder", 1.0, 0, 1, WHITE, (0, 0), col=0)
    roof = "roof_tile" if rng.random() < 0.65 else "roof_slate"
    rise = 2.9
    ov = 0.45
    dr = rise * ov / (bd / 2)
    rt = (*(np.array([(1, 1, 1), (.8, .8, .82), (1.1, .95, .85)][int(rng.integers(3))])), 1)
    for s in (1, -1):
        hw = bw / 2 + ov
        quad(roof, W(-hw * s, wh - dr, (bd / 2 + ov) * s), W(-hw * s, wh + rise, 0), W(hw * s, wh + rise, 0), W(hw * s, wh - dr, (bd / 2 + ov) * s), c=rt)
        quad("wood", W(hw * s, wh - dr - .03, (bd / 2 + ov) * s), W(hw * s, wh + rise - .03, 0), W(-hw * s, wh + rise - .03, 0), W(-hw * s, wh - dr - .03, (bd / 2 + ov) * s), c=(1.2, 1.2, 1.2, 1), col=0)
        p = bw / 2 * s
        tri("render" if white else "brick_red", W(p, wh, bd / 2 * s), W(p, wh + rise, 0), W(p, wh, -bd / 2 * s), [(0, 0), (4, rise), (8, 0)], t4)
    fr = (1.6, 1.6, 1.55, 1)
    dc = DOORS[int(rng.integers(len(DOORS)))]
    obox("render", W(-2.2, 1.1, 4.0), yaw, (1.4, 2.35, 0.14), fr, col=0)
    obox("flat", W(-2.2, 1.05, 4.05), yaw, (1.0, 2.1, 0.14), (*dc, 1), col=0)
    obox("glow", W(-2.2, 1.65, 4.13), yaw, (0.55, 0.32, 0.02), (*(np.array([0.9, 0.65, 0.3]) * rng.uniform(0.05, 0.9)), 1), col=0, near=1)
    obox(roof, W(-2.2, 2.55, 4.6), yaw, (2.1, 0.12, 1.4), rt, col=0, bottom=True, pitch=-0.14)
    for q in (-3.1, -1.3):
        obox("wood", W(q, 1.25, 5.15), yaw, (0.1, 2.5, 0.1), fr, col=0, near=1)
    obox("concrete", W(-2.2, 0.03, 4.8), yaw, (1.9, 0.14, 1.5), WHITE, col=0)
    if rng.random() < 0.6:
        obox("glow_hot", W(-1.25, 2.1, 4.12), yaw, (0.13, 0.2, 0.13), (1, 0.75, 0.4, 1), col=0, near=1)
    # Bay window.
    for l0, l1, n in (((0.7, 4.0), (1.2, 4.8), .34), ((1.2, 4.8), (3.5, 4.8), 1), ((3.5, 4.8), (4.0, 4.0), .34)):
        wall(l0, l1, 0.0, 2.75, 0 if n == 1 else .33, n if n == 1 else .67, 1, 2)
    obox(roof, W(2.35, 2.86, 4.35), yaw, (3.6, 0.14, 1.25), rt, col=0, bottom=True, pitch=-0.12)
    prop("chimney", *W(3.3, wh + rise - 0.9, 0), yaw)
    if rng.random() < 0.5:
        prop("satellite_dish", *W(4.4, 4.9, 4.05), yaw)
    drive = rng.random() < 0.75
    if drive:
        ground_strip(W, 5.0 - 1.4 - 0.6, 4.6, 10.9, 2.7, "asphalt" if rng.random() < 0.5 else "paving", h)
    ground_strip(W, -2.2, 5.4, 10.9, 1.2, "paving", h)
    # Front garden.
    kind = ["hedge_1m", "wall_garden", "fence_low"][int(rng.integers(3))]
    step = 1.0 if kind == "hedge_1m" else 2.0
    lx = -7.0
    while lx < 7.0:
        m = lx + step / 2
        if not (-3.3 < m < -1.1) and not (drive and 1.4 < m < 4.8):
            place_on(W, kind, m, 10.4, yaw, h)
        lx += step
    # Side fences to the back garden.
    for k in range(6):
        place_on(W, "fence_wood", -7.3, 2.0 - k * 2.0, yaw + math.pi / 2, h)
    for k, nm in enumerate(["bin_wheelie", "bin_wheelie"]):
        if rng.random() < 0.6:
            place_on(W, nm, -4.6 + k * 0.7, 4.55, yaw, h)
    if rng.random() < 0.55:
        place_on(W, ["tree_small", "tree_birch", "tree_small", "bush"][int(rng.integers(4))], rng.uniform(-6, -3.6), rng.uniform(6.5, 9.0), yaw, h, rng.uniform(0.7, 1.05))
    for _ in range(int(rng.integers(0, 4))):
        place_on(W, ["bush", "flowers", "garden_gnome", "bird_bath"][int(rng.choice(4, p=[.45, .4, .1, .05]))], rng.uniform(-1, 1.2), rng.uniform(6, 10), rng.uniform(0, 6), h)
    for _ in range(int(rng.integers(0, 3))):
        nm = ["shed", "trampoline", "washing_line", "bbq", "greenhouse", "swing_set", "tree_small", "tree_birch"][int(rng.integers(8))]
        place_on(W, nm, rng.uniform(-4, 4), rng.uniform(-13, -8), yaw + int(rng.integers(4)) * math.pi / 2, h)


house_u = unary_union([h["rect"] for h in L.houses])
no_go = unary_union([road.buffer(0.3), pave.buffer(0.1), river.buffer(1.5)])
shapely.prepare(no_go)
house_tree = shapely.STRtree([h["rect"].buffer(0.8) for h in L.houses])


def place_on(W, name, lx, lz, yaw, h, scale=1.0):
    x, _y, z = W(lx, 0, lz)
    p = Point(x, z)
    if shapely.contains_xy(no_go, x, z) or shapely.contains_xy(taken, x, z) or len(house_tree.query(p, predicate="within")):
        if not (name == "bin_wheelie"):
            return
    prop(name, x, land_y(np.array([[x, z]]))[0] - 0.02, z, yaw, scale)


def ground_strip(W, cx, z0, z1, w, mat, h):
    n = 4
    for k in range(n):
        a, b = z0 + (z1 - z0) * k / n, z0 + (z1 - z0) * (k + 1) / n
        c = [W(cx - w / 2, 0, b), W(cx - w / 2, 0, a), W(cx + w / 2, 0, a), W(cx + w / 2, 0, b)]
        xz = np.array([(q[0], q[2]) for q in c])
        y = land_y(xz) + 0.06
        quad(mat, *[(q[0], yy, q[2]) for q, yy in zip(c, y)], col=0, near=1)


for h in L.houses:
    house(h)
print("houses ok")

# ---------------------------------------------------------------- street furniture
stop_p = [(s["x"], s["z"]) for s in B.stops]
shop_p = [(s["x"], s["z"]) for s in B.shops]
place_front = unary_union([rect(q["x"] + math.sin(q["yaw"]) * (q["d"] / 2 + 5), q["z"] + math.cos(q["yaw"]) * (q["d"] / 2 + 5), q["yaw"], q["w"] * 0.7, 12) for q in L.places])
pools = []


def clear(p, r=2.2):
    return all((p[0] - a) ** 2 + (p[1] - b) ** 2 > (r + 2.6) ** 2 for a, b in stop_p) and all((p[0] - a) ** 2 + (p[1] - b) ** 2 > (r + 1.6) ** 2 for a, b in shop_p) \
        and not shapely.contains_xy(place_front, p[0], p[1])


mouths = [(m["x"], 621.0, 9.0) for m in marks if m["name"] == "Pier"]
bridge_ends = unary_union([e["line"].buffer(e["half"] + e["pave"] + 0.9) for e in E if e["bridge"]])
shapely.prepare(bridge_ends)


def side_item(name, e, s, side, off, face_road=True, scale=1.0, force=False, r=1.0):
    f, n = frontage(e, s, side, off)
    if shapely.contains_xy(bridge_ends, f[0], f[1]) or any((f[0] - a) ** 2 + (f[1] - b) ** 2 < c * c for a, b, c in mouths):
        return None
    if not force and not clear(f, r):
        return None
    if shapely.contains_xy(road, f[0], f[1]) or shapely.contains_xy(river, f[0], f[1]):
        return None
    y = road_y(np.array([f]))[0] + (KERB if e["pave"] else 0.02)
    yaw = math.atan2(-n[0], -n[1]) if face_road else math.atan2(n[0], n[1])
    prop(name, f[0], y, f[1], yaw, scale)
    return f, n, y


def lamp(e, s, side):
    d = district(*e["line"].interpolate(s).coords[0])
    nm = "lamp_prom" if e["name"] == "Marine Parade" else ("lamp_old" if d == "oldtown" or e["name"] == "The Circus" else ("lamp_main" if e["cls"] == "main" else "lamp_street"))
    off = -(e["pave"] - 0.85) if e["pave"] else 0.6
    q = side_item(nm, e, s, side, off, force=False, r=0.4)
    if q is None:
        return
    f, n, y = q
    reach = {"lamp_prom": 0.0, "lamp_old": 0.0, "lamp_main": 1.8, "lamp_street": 1.4}[nm]
    c = {"lamp_prom": (1, .82, .6), "lamp_old": (1, .74, .42), "lamp_main": (1, .62, .28), "lamp_street": (1, .68, .36)}[nm]
    if d in ("suburb", "eastbank"):
        c = (1, .78, .5)
    pools.append((f[0] - n[0] * reach, f[1] - n[1] * reach, {"lamp_prom": 6.5, "lamp_old": 6.0, "lamp_main": 10.0, "lamp_street": 8.5}[nm], c))


for k, e in enumerate(E):
    if e["bridge"]:
        continue
    a, b = e["strip"]
    a, b = a + 1.5, b - 1.5
    if b - a < 6:
        continue
    d = district(*e["line"].interpolate(0.5, normalized=True).coords[0])
    gap = {"main": 26, "street": 27, "lane": 46}[e["cls"]]
    n = max(1, int(round((b - a) / gap)))
    for i in range(n):
        lamp(e, a + (b - a) * (i + 0.5) / n, 1 if i % 2 == 0 else -1)
    if e["cls"] == "lane":
        for s in np.arange(a, b, 2.0):                      # crash barrier on the valley side
            for side in (1, -1):
                f, nn = frontage(e, s, side, 0.9)
                if hy(*(f + nn * 6)) < hy(*f) - 1.0:
                    side_item("guard_rail", e, s, side, 0.75, force=True)
        continue
    trees = {"suburb": 0.75, "midtown": 0.45, "downtown": 0.35, "seafront": 0.5, "eastbank": 0.3, "oldtown": 0.2, "estate": 0.35, "docks": 0.0, "hill": 0.3}.get(d, 0.3)
    prom = e["name"] in ("Marine Parade",)
    if rng.random() < trees or prom:
        sp = 15.0
        for s in np.arange(a + 5, b - 3, sp):
            for side in (1, -1):
                nm = "tree_palm" if d == "seafront" or prom else ("tree_plane" if d != "suburb" else ["tree_birch", "tree_plane", "tree_small"][k % 3])
                side_item(nm, e, s + rng.uniform(-1, 1), side, -(e["pave"] - 1.0), scale=rng.uniform(0.75, 1.1) * (0.8 if nm == "tree_plane" else 1.0), r=0.5)
    pool_ = {"downtown": ["bin", "bench", "cable_box", "bollard", "parking_meter", "newspaper_stand", "a_board", "planter", "phone_box", "post_box", "bike_rack", "bins_bags"],
             "midtown": ["bin", "bins_bags", "cable_box", "parking_meter", "post_box", "phone_box", "a_board", "bin_wheelie", "bench"], "oldtown": ["bollard_stone", "a_board", "cafe_table", "planter", "bin", "phone_box", "bench"],
             "seafront": ["bench", "bin", "cafe_table", "planter", "a_board", "phone_box", "bike_rack"], "eastbank": ["bin", "bike_rack", "cable_box", "bench", "planter", "bins_bags"],
             "estate": ["bin", "bins_bags", "bin_wheelie", "cable_box"], "docks": ["bollard", "pallet", "cable_box"], "suburb": ["post_box", "cable_box", "road_sign_30", "bin"], "hill": ["bin"]}[d]
    dens = {"downtown": 13, "oldtown": 13, "seafront": 15, "midtown": 19, "eastbank": 20}.get(d, 45)
    for s in np.arange(a + 3, b - 2, dens):
        for side in (1, -1):
            if rng.random() < 0.65:
                nm = pool_[int(rng.integers(len(pool_)))]
                wall_side = nm in ("a_board", "cafe_table", "bins_bags", "bin_wheelie", "phone_box", "cable_box")
                side_item(nm, e, s + rng.uniform(-3, 3), side, -0.75 if wall_side else -(e["pave"] - 1.05), face_road=not nm == "a_board")
    for s in np.arange(a + 10, b, 38):
        f, _n = frontage(e, s, 1, -(e["pave"] + 0.35))
        prop("drain", f[0], road_y(np.array([f]))[0] + 0.012, f[1], B.yaw_of(B.edge_dir(e, s)))
        p = e["line"].interpolate(s + 11)
        if rng.random() < 0.6:
            prop("manhole", p.x, road_y(np.array([[p.x, p.y]]))[0] + 0.012, p.y, rng.uniform(0, 6))
    if rng.random() < 0.5 and d != "docks":
        side_item("street_sign", e, a + 0.8, 1, -0.35, force=True)
    if d in ("downtown", "midtown", "eastbank") and rng.random() < 0.05:
        side_item("scaffold", e, (a + b) / 2, 1, -0.8)
# Railings on the water side.
sea_edge = N.coast.buffer(-4)
for e in E:
    if e["name"] not in ("Marine Parade", "Quayside", "Eastbank Road", "Dock Road", "Clifftop Drive"):
        continue
    a, b = e["strip"]
    for s in np.arange(a + 1, b - 1, 2.0):
        for side in (1, -1):
            f, n = frontage(e, s, side, -0.12)
            far = f + n * 14
            if shapely.contains_xy(all_faces, far[0], far[1]):
                continue
            drop = hy(*f) - hy(*(f + n * 10))
            if e["name"] == "Marine Parade" and int(s / 2) % 22 in (0, 1):
                continue                                  # gaps to the beach
            nm = "railing_sea" if e["name"] == "Marine Parade" else ("railing_iron" if e["name"] in ("Quayside", "Eastbank Road") else ("guard_rail" if drop > 1.2 else None))
            if nm:
                side_item(nm, e, s, side, -0.12, force=True)
for q in polys(river):
    c = LineString(q.exterior.coords)
    for s in np.arange(1, c.length, 2.0):
        p, r = c.interpolate(s), c.interpolate(s + 0.5)
        if N.sample(N.d_coast, [(p.x, p.y)])[0] < 25 or any(e["bridge"] and e["line"].distance(p) < e["half"] + e["pave"] + 0.8 for e in E):
            continue
        v = np.array([r.x - p.x, r.y - p.y]); v /= np.linalg.norm(v)
        nn = np.array([-v[1], v[0]])
        if shapely.contains_xy(river, p.x + nn[0], p.y + nn[1]):
            nn = -nn
        x, z = p.x + nn[0] * 0.35, p.y + nn[1] * 0.35
        prop("river_wall_top", x, land_y(np.array([[x, z]]))[0] - 0.03, z, math.atan2(nn[0], nn[1]))

# ---------------------------------------------------------------- parks, woods, beach, yards
grid_used = {}


def free(x, z, r):
    k = (int(x // 6), int(z // 6))
    for i in range(-2, 3):
        for j in range(-2, 3):
            for a, b, c in grid_used.get((k[0] + i, k[1] + j), ()):
                if (a - x) ** 2 + (b - z) ** 2 < (r + c) ** 2:
                    return False
    grid_used.setdefault(k, []).append((x, z, r))
    return True


bld_u = unary_union([b["poly"] for b in L.buildings]).union(house_u)
keep = unary_union([road.buffer(1.2), pave.buffer(0.5), river.buffer(3), taken, bld_u.buffer(1.0), place_front])
shapely.prepare(keep)


def scatter(poly, names, density, r, smin=0.8, smax=1.2, cond=None):
    if poly.is_empty:
        return
    x0, z0, x1, z1 = poly.bounds
    m = int(poly.area * density)
    shapely.prepare(poly)
    X, Z = rng.uniform(x0, x1, m * 6 + 20), rng.uniform(z0, z1, m * 6 + 20)
    ok = shapely.contains_xy(poly, X, Z) & ~shapely.contains_xy(keep, X, Z)
    X, Z = X[ok][:m], Z[ok][:m]
    if not len(X):
        return
    Y = land_y(np.column_stack([X, Z]))
    for x, z, y in zip(X, Z, Y):
        if (cond is None or cond(x, z, y)) and free(x, z, r):
            prop(names[int(rng.integers(len(names)))], x, y - 0.05, z, rng.uniform(0, 6.28), rng.uniform(smin, smax))


for f in L.parks:
    q = f.difference(pave).difference(road).buffer(-2)
    c = f.representative_point()
    paths = []
    ents = [np.array(f.exterior.interpolate(t, normalized=True).coords[0]) for t in (0.08, 0.33, 0.58, 0.83)]
    ctr = np.array(c.coords[0])
    for i, en in enumerate(ents):
        paths.append(LineString(N.curve(en, (ctr - en) / np.linalg.norm(ctr - en), ctr, np.array([math.cos(i * 1.57 + 0.4), math.sin(i * 1.57 + 0.4)]))))
    paths.append(Point(ctr).buffer(9).exterior)
    pu = unary_union([p.buffer(1.5) for p in paths]).intersection(f.difference(pave).difference(road)).difference(taken)
    ground(pu, "gravel", land_y, 4.0, lift=0.03, col=0)
    keep = keep.union(pu.buffer(0.7))
    shapely.prepare(keep)
    for p in paths:
        for s in np.arange(9, p.length - 5, 21):
            a, b = p.interpolate(s), p.interpolate(s + 0.5)
            v = np.array([b.x - a.x, b.y - a.y]); v /= np.linalg.norm(v)
            nn = np.array([-v[1], v[0]])
            for nm, o, ds in (("lamp_old", 2.0, 0), ("bench_park", -2.1, 5)):
                x, z = a.x + nn[0] * o + v[0] * ds, a.y + nn[1] * o + v[1] * ds
                if shapely.contains_xy(taken, x, z) or not shapely.contains_xy(q, x, z):
                    continue
                prop(nm, x, land_y(np.array([[x, z]]))[0], z, math.atan2(-nn[0] * np.sign(o), -nn[1] * np.sign(o)))
                if nm == "lamp_old":
                    pools.append((x, z, 6.0, (1, .74, .42)))
    if not shapely.contains_xy(taken, *ctr):
        prop("bandstand" if f.area > 14000 else "statue", ctr[0], land_y(np.array([ctr]))[0], ctr[1])
    scatter(q, ["tree_oak", "tree_plane", "tree_birch", "tree_oak"], 0.006, 4.0, 0.8, 1.25)
    scatter(q, ["bush", "flowers", "grass_tuft", "grass_tuft"], 0.012, 1.0)
    scatter(q, ["picnic_table", "log"], 0.0004, 2.5)
wood = L.hillblock.difference(road.buffer(3)).difference(pave)
scatter(wood, ["tree_pine", "tree_pine", "tree_oak", "tree_birch"], 0.0105, 2.4, 0.8, 1.35)
scatter(wood, ["bush", "rock", "log", "grass_tuft", "grass_tuft", "rock_big"], 0.007, 1.2, 0.7, 1.4)
prop("statue", N.CIRCUS[0], 0, N.CIRCUS[1]) if False else None
scatter(Point(N.CIRCUS).buffer(N.CIRCUS_R - 10), ["flowers", "bush"], 0.05, 1.0)
fringe = land.difference(all_faces).difference(road).difference(pave).difference(Point(N.CIRCUS).buffer(60))
beach = fringe.intersection(box(-900, 380, 200, 900))
other = fringe.difference(box(-900, 380, 200, 900))
sandy = lambda x, z, y: 0.9 < y < 4.6
scatter(beach, ["deck_chair", "deck_chair", "parasol", "beach_hut", "beach_hut_b", "beach_hut_c", "rowing_boat", "rock"], 0.0035, 2.0, 0.95, 1.05, sandy)
scatter(beach, ["tree_palm"], 0.0012, 4.0, 0.8, 1.2, lambda x, z, y: y > 2.2)
west = other.intersection(box(-1200, -920, 60, 380))
east = other.difference(box(-1200, -920, 60, 920))
scatter(west, ["container_red", "container_blue", "container_green", "container_grey"], 0.0011, 5.5, 1, 1, lambda x, z, y: y > 2.0 and x < -330 and z < -250)
scatter(west, ["barrel", "crate", "pallet", "tyre_stack", "cable_drum", "bush"], 0.003, 1.4, 1, 1, lambda x, z, y: y > 1.6)
scatter(east, ["tree_pine", "tree_oak", "tree_birch"], 0.0035, 3.0, 0.8, 1.3, lambda x, z, y: y > 2.6)
scatter(fringe, ["bush", "grass_tuft", "grass_tuft", "rock", "rock_big"], 0.006, 1.2, 0.7, 1.4, lambda x, z, y: y > 0.6)
scatter(other, ["reeds", "rock_big"], 0.003, 1.3, 0.8, 1.5, lambda x, z, y: 0.2 < y < 1.6)
for d, y in L.yards:
    if d == "docks":
        scatter(y, ["container_red", "container_blue", "container_green", "container_grey"], 0.0035, 4.6, 1, 1)
        scatter(y, ["pallet", "barrel", "crate", "tyre_stack", "fork_lift", "cable_drum", "skip"], 0.006, 1.6, 1, 1)
    elif d == "estate":
        scatter(y, ["tree_birch", "tree_small", "bush", "bush"], 0.004, 3.0)
        scatter(y, ["bin_dumpster", "skip", "bins_bags", "swing_set", "slide", "basketball_hoop", "tyre_stack", "washing_line"], 0.0016, 2.5, 1, 1)
    else:
        scatter(y, ["bin_dumpster", "bins_bags", "bin_wheelie", "crate", "skip", "pallet", "tree_small", "bush"], 0.009, 1.8, 0.9, 1.1)
gardens = unary_union([f for d, f in L.zones if d == "suburb"]).difference(pave.buffer(16)).difference(house_u.buffer(5)).difference(road.buffer(14))
scatter(gardens, ["tree_small", "tree_oak", "tree_birch", "bush", "bush"], 0.0055, 3.0, 0.7, 1.1)
for b in L.buildings:
    pass
# Bus poles and shelters, shops.
for s in B.stops:
    d = np.array([-math.sin(s["yaw"]), -math.cos(s["yaw"])])
    n = np.array([d[1], -d[0]])           # left = away from the road
    p = np.array([s["x"], s["z"]])
    q = p - n * 0.9
    prop("bus_shelter", q[0], s["y"], q[1], math.atan2(-n[0], -n[1]))
    q = p - n * 2.3 + d * 3.6
    prop("bus_pole", q[0], s["y"], q[1], math.atan2(-n[0], -n[1]))
for s in B.shops:
    nm = {"kebab": "kebab_van", "offy": "offy_front", "atm": "atm", "taxi": "taxi_sign", "ticket": "ticket_machine"}[s["type"]]
    prop(nm, s["x"], s["y"], s["z"], s["yaw"])

# ---------------------------------------------------------------- light pools
for x, z, r, c in pools:
    m = 5
    t = np.linspace(-1, 1, m + 1)
    XX, ZZ = np.meshgrid(x + t * r, z + t * r)
    xz = np.column_stack([XX.ravel(), ZZ.ravel()])
    y = np.where(shapely.contains_xy(_paved, xz[:, 0], xz[:, 1]), road_y(xz) + KERB, land_y(xz)) + 0.05
    uv = np.column_stack([np.tile((t + 1) / 2, m + 1), np.repeat((t + 1) / 2, m + 1)])
    I = []
    for j in range(m):
        for i in range(m):
            a = j * (m + 1) + i
            I += [a, a + 1, a + m + 2, a, a + m + 2, a + m + 1]
    put(surf(x, z, "pool", 0), np.column_stack([xz[:, 0], y, xz[:, 1]]), (0, 1, 0), uv, (0, 0), (*c, 1), I)

# ---------------------------------------------------------------- write
B.W["props"] = {k: [w for v in vs for w in v] for k, vs in props.items()}
B.W["signs"] = signs
B.write()
head, blob, off = [], [], 0
for (cx, cz, mat, col, near), s in S.items():
    p, n, u, v, c = [np.concatenate(a).astype("<f4") for a in (s.p, s.n, s.u, s.v, s.c)]
    i = np.concatenate(s.i).astype("<i4")
    head.append([cx, cz, mat, len(p), len(i), col, near])
    # Merge equal vertices is not needed. Keep the arrays simple.
    for a in (p, n, u, v, c, i):
        blob.append(a.tobytes())
raw = b"".join(blob)
z = zlib.compress(raw, 7)
h = json.dumps({"chunk": CH, "surfaces": head, "raw": len(raw)}, separators=(",", ":")).encode()
with open(os.path.join(B.OUT, "geo.bin"), "wb") as f:
    f.write(struct.pack("<I", len(h)) + h + z)
print("surfaces", len(S), "verts", sum(x[3] for x in head), "tris", sum(x[4] for x in head) // 3, "raw MB", len(raw) / 1e6, "zip MB", len(z) / 1e6)
print("props", sum(len(v) for v in props.values()), sorted(((len(v), k) for k, v in props.items()), reverse=True)[:14])
by = {}
for x in head:
    by[x[2]] = by.get(x[2], 0) + x[4] // 3
print(sorted(((v, k) for k, v in by.items()), reverse=True))
