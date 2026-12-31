"""Stage 2: road heights, terrain, plots, places. Writes nothing. See bake.py."""
import json, math, heapq, os
import numpy as np
import shapely
from shapely import affinity
from shapely.geometry import LineString, Point, Polygon, MultiPolygon, box
from shapely.ops import unary_union, polygonize, substring
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, gaussian_filter1d, distance_transform_edt
import network as N
from network import X0, X1, Z0, Z1, RES, NX, NZ, P, HALF, PAVE, river, coast, land, district

rng = np.random.default_rng(77)
g = N.build_graph()
E = g.edges
for e in E:
    c = np.asarray(e["line"].segmentize(3.0).coords)
    e["xz"] = c
    e["half"], e["pave"] = HALF[e["cls"]], PAVE[e["cls"]]
    e["dead"] = g.degree(e["a"]) == 1 or g.degree(e["b"]) == 1
T = N.T


def polys(x):
    if x.is_empty:
        return []
    return [q for q in (x.geoms if hasattr(x, "geoms") else [x]) if q.geom_type == "Polygon" and q.area > 0.5]


# ---------------------------------------------------------------- road heights
Ts = gaussian_filter(T, 7)
node_y = N.sample(Ts, np.array(g.nodes))
MAX_GRADE = 0.105
for _ in range(400):            # limit the grade between nodes
    worst = 0
    for e in E:
        if e["bridge"]:
            continue
        L = e["line"].length
        d = node_y[e["b"]] - node_y[e["a"]]
        lim = MAX_GRADE * 0.9 * L
        if abs(d) > lim:
            m = (abs(d) - lim) * 0.5 * math.copysign(1, d)
            node_y[e["a"]] += m
            node_y[e["b"]] -= m
            worst = max(worst, abs(m))
    if worst < 0.01:
        break
for e in E:
    c = e["xz"]
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(c, axis=0).T))]
    L = s[-1]
    ya, yb = node_y[e["a"]], node_y[e["b"]]
    if e["bridge"]:
        y = ya + (yb - ya) * s / L + 4.2 * np.sin(np.pi * s / L) ** 2
    else:
        y = N.sample(Ts, c)
        n = max(1.0, 26 / (L / (len(s) - 1)))
        y = gaussian_filter1d(y, n, mode="nearest")
        lin = lambda q0, q1: q0 + (q1 - q0) * s / L
        y = y + lin(ya - y[0], yb - y[-1])
        # Flat for 9 m at the junctions, then limit the grade.
        w = np.clip(np.minimum(s, L - s) / 22.0, 0, 1)
        w = w * w * (3 - 2 * w)
        y = y * w + np.where(s < L / 2, ya, yb) * (1 - w)
        for _ in range(60):
            dy = np.diff(y)
            ds = np.diff(s)
            over = np.abs(dy) > 0.13 * ds
            if not over.any():
                break
            y[1:-1] = 0.25 * y[:-2] + 0.5 * y[1:-1] + 0.25 * y[2:]
    e["y"], e["s"] = y, s
    e["len"] = L

# ---------------------------------------------------------------- surfaces
land_e = [e for e in E if not e["bridge"]]
end_disc = [Point(g.nodes[n]).buffer(9.5, 16) for n in range(len(g.nodes)) if g.degree(n) == 1]


def buf(e, r):
    return e["line"].buffer(r, 8)


def closing(p, r):
    return p.buffer(r, 6).buffer(-r, 6)


road = closing(unary_union([buf(e, e["half"]) for e in land_e] + end_disc), 5.0).simplify(0.06)
for name, a, b in N.BRIDGES:   # apron from the junction to the river
    e = next(x for x in E if x["name"] == name)
    road = road.union(buf(e, e["half"]).difference(river.buffer(0.2)))
road = closing(road, 5.0).simplify(0.06)
pave = closing(unary_union([buf(e, e["half"] + e["pave"]) for e in land_e if e["pave"] > 0] + [d.buffer(3) for d in end_disc]
                           + [buf(e, e["half"] + e["pave"]).difference(river) for e in E if e["bridge"]]), 3.0).difference(road).intersection(land)
road = road.intersection(land)
paved = road.union(pave).buffer(0.01)

# ---------------------------------------------------------------- railway
RAIL_Y = 14.5
RAIL_R = 420.0


def fillet(pts, r):
    out = [np.array(pts[0], float)]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        a, b, c = map(lambda q: np.array(q, float), (a, b, c))
        u, v = (a - b) / np.linalg.norm(a - b), (c - b) / np.linalg.norm(c - b)
        ang = math.acos(np.clip(u @ v, -1, 1))
        t = r / math.tan(ang / 2)
        p, q = b + u * t, b + v * t
        n = max(6, int(np.linalg.norm(q - p) / 6))
        ctr = b + (u + v) / np.linalg.norm(u + v) * (r / math.sin(ang / 2))
        a0, a1 = math.atan2(*(p - ctr)[::-1]), math.atan2(*(q - ctr)[::-1])
        da = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        for k in range(n + 1):
            th = a0 + da * k / n
            out.append(ctr + r * np.array([math.cos(th), math.sin(th)]))
    out.append(np.array(pts[-1], float))
    return np.array(out)


rail = LineString(fillet(N.RAIL_PTS, RAIL_R)).segmentize(6.0)
PLAT = 32.0
RUN = 17.0


def rail_frame(s):
    p, q = rail.interpolate(s - 1), rail.interpolate(s + 1)
    d = np.array([q.x - p.x, q.y - p.y])
    d /= np.linalg.norm(d)
    c = np.array(rail.interpolate(s).coords[0])
    return c, d, np.array([-d[1], d[0]])


def oriented(c, d, l0, l1, w0, w1):
    n = np.array([-d[1], d[0]])
    return Polygon([c + d * l0 + n * w0, c + d * l1 + n * w0, c + d * l1 + n * w1, c + d * l0 + n * w1])


stations = []
for title, x, lo, hi in [("West End", -600, -690, -500), ("Central", -245, -330, -150), ("Riverside", 10, -70, 40), ("Eastbank", 455, 400, 540), ("Suburbia Park", 770, 690, 850)]:
    best = None
    for s in np.arange(PLAT + 25, rail.length - PLAT - 25, 3.0):
        c, d, n = rail_frame(s)
        if not lo < c[0] < hi:
            continue
        # Straight track only.
        if abs(rail_frame(s - PLAT)[1] @ rail_frame(s + PLAT)[1]) < 0.99995:
            continue
        for ends in ((1, 1), (-1, -1), (1, -1), (-1, 1)):
            bad = 0.0
            for side, en in zip((-1, 1), ends):
                st = oriented(c, d, en * PLAT, en * (PLAT + RUN + 3), side * 5.9, side * 9.0)
                bad += st.intersection(road).area
            bad = bad + abs(c[0] - x) * 0.02
            if best is None or bad < best[0]:
                best = (bad, s, ends, c, d)
    stations.append(dict(name=title, s=float(best[1]), ends=[int(q) for q in best[2]], c=best[3], d=best[4]))
    print("station", title, "conflict %.1f" % best[0], best[3].round())
rail_zone = unary_union([rail.buffer(8.5, cap_style="flat")] + [oriented(t["c"], t["d"], -PLAT - RUN - 4, PLAT + RUN + 4, -11, 11) for t in stations])

# ---------------------------------------------------------------- blocks and plots
faces = [f for f in g.blocks]
reserved = []


def fits(poly, zone, others, margin=0.0):
    return zone.contains(poly) and all(not poly.intersects(o) for o in others)


def frontage(e, s, side, setback):
    """Point beside an edge and the outward direction of the plot (away from the road)."""
    p = np.array(e["line"].interpolate(s).coords[0])
    q = np.array(e["line"].interpolate(min(e["len"], s + 1)).coords[0]) - np.array(e["line"].interpolate(max(0, s - 1)).coords[0])
    q /= np.linalg.norm(q)
    n = np.array([q[1], -q[0]]) * side            # left of a->b when side = 1 (x east, z south)
    return p + n * (e["half"] + e["pave"] + setback), n


def place(title, dist, w, d, setback, near, extra=1.0):
    """Finds a flat rectangle of w x d with its front on a street."""
    best = None
    zone = land.buffer(-3).difference(paved).difference(rail_zone)
    shapely.prepare(zone)
    for e in E:
        if e["bridge"] or e["dead"] or e["cls"] == "lane" or e["name"] == "The Circus":
            continue
        for s in np.arange(18 + w / 2, e["len"] - 18 - w / 2, 4.0):
            for side in (1, -1):
                f, n = frontage(e, s, side, setback)
                c = f + n * (d / 2 + 0.3)
                if district(*c) not in dist:
                    continue
                t = np.array([-n[1], n[0]])
                r = Polygon([c + t * a * (w / 2 + extra) + n * b * (d / 2 + (extra if b > 0 else 0)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
                if not zone.contains(r) or any(r.intersects(o) for o in reserved):
                    continue
                hs = N.sample(Ts, np.array(r.exterior.coords))
                sc = math.hypot(c[0] - near[0], c[1] - near[1]) + (hs.max() - hs.min()) * 25
                if best is None or sc < best[0]:
                    k = int(np.searchsorted(e["s"], s))
                    best = (sc, c, n, r, float(np.interp(s, e["s"], e["y"])), e["name"])
    if best is None:
        raise SystemExit("no place for " + title)
    _s, c, n, r, y, street = best
    reserved.append(r)
    # Front faces the road = -n. Local +Z is the front. yaw so that basis.z = -n.
    return dict(name=title, x=float(c[0]), z=float(c[1]), y=y + 0.1, yaw=math.atan2(-n[0], -n[1]), w=w, d=d, street=street, rect=r)


venues = [place("Club Regret", ("downtown",), 40, 30, 1.0, (-40, 20)), place("The Legless Arms", ("oldtown",), 26, 18, 1.0, (-420, -300)),
          place("Dave's House Party", ("estate", "seafront"), 20, 16, 5.0, (-640, 330))]
police = place("Police", ("downtown", "midtown"), 46, 30, 8.0, (-260, -120))
hospital = place("Hospital", ("midtown", "seafront"), 60, 36, 9.0, (20, 420))
church = place("Church", ("oldtown", "midtown"), 18, 36, 6.0, (-330, -160))
places = venues + [police, hospital, church]

parks = [f for f in faces if any(Point(q).within(f) for q in N.PARKS)]
hillblock = [f for f in faces if Point(N.SWITCHBACK[7]).within(f)][0]
fronts = []                       # keep the ground between a place and its street free
for q in places:
    c, sn = math.cos(q["yaw"]), math.sin(q["yaw"])
    fronts.append(Polygon([(q["x"] + c * a * q["w"] / 2 + sn * b, q["z"] - sn * a * q["w"] / 2 + c * b) for a, b in ((-1, 0), (1, 0), (1, q["d"] / 2 + 12), (-1, q["d"] / 2 + 12))]))
blocked = unary_union(reserved + fronts).buffer(1.5)
buildings, houses, yards, zones = [], [], [], []


def quad_cells(inner, depth, lo, hi, corner_min=9):
    """Cells along the edge of a block. They follow the curve of the street."""
    ring = inner.difference(inner.buffer(-depth, join_style="mitre"))
    ext = inner.exterior.simplify(0.25)
    L = ext.length
    cuts, s = [], rng.uniform(0, lo)
    corners = []
    cc = np.asarray(ext.coords)[:-1]
    for i in range(len(cc)):
        a, b, c = cc[i - 1], cc[i], cc[(i + 1) % len(cc)]
        u, v = b - a, c - b
        if np.linalg.norm(u) < 1e-6 or np.linalg.norm(v) < 1e-6:
            continue
        t = abs((math.atan2(v[1], v[0]) - math.atan2(u[1], u[0]) + math.pi) % (2 * math.pi) - math.pi)
        if t > 0.6:
            corners.append(ext.project(Point(b)))
    start = s
    while s < start + L - lo * 0.6:
        hit_ = [((c - s + L / 2) % L) - L / 2 for c in corners]
        hit_ = [q for q in hit_ if abs(q) < corner_min]
        if hit_:
            s += max(hit_) + corner_min + 0.1
            continue
        cuts.append(s % L)
        s += rng.uniform(lo, hi)
    segs = []
    ccw = ext.is_ccw
    for s in cuts:
        p = np.array(ext.interpolate(s).coords[0])
        q = np.array(ext.interpolate((s + 0.7) % L).coords[0]) - np.array(ext.interpolate((s - 0.7) % L).coords[0])
        q /= np.linalg.norm(q)
        n = np.array([-q[1], q[0]]) * (1 if ccw else -1)
        segs.append(LineString([p - n * 1.0, p + n * depth * 1.45]))
    lines = [ring.boundary] + segs
    return [c for c in polygonize(unary_union(lines)) if not c.interiors and ring.buffer(0.1).contains(c)]


def add_building(poly, h, style, kind, dist, roof="flat", block=None):
    poly = poly.simplify(0.18)
    if poly.geom_type != "Polygon" or poly.area < 28:
        return None
    b = dict(poly=shapely.geometry.polygon.orient(poly.normalize(), 1.0), h=h, style=style, kind=kind, dist=dist, roof=roof, seed=int(rng.integers(0, 999)))
    buildings.append(b)
    return b


STOREYS = {"downtown": (4, 7), "midtown": (3, 4), "oldtown": (2, 4), "seafront": (3, 5), "eastbank": (3, 6), "estate": (3, 4), "docks": (2, 3)}
for f in faces:
    c = f.representative_point()
    d = district(c.x, c.y)
    inner = f.buffer(-0.01).difference(paved).difference(river.buffer(9))
    zones.append((d if f not in parks and f is not hillblock else ("park" if f in parks else "wood"), f))
    if f in parks or f is hillblock:
        continue
    zone = inner.difference(rail_zone).difference(blocked)
    for q in polys(zone):
        q = q.buffer(-0.4, join_style="mitre").buffer(0.0)
        for part in polys(q):
            if part.area < 90:
                continue
            if d == "suburb":
                used = []
                ext = part.exterior.simplify(0.4)
                L = ext.length
                s = rng.uniform(0, 8)
                while s < L:
                    p = np.array(ext.interpolate(s).coords[0])
                    t = np.array(ext.interpolate((s + 3) % L).coords[0]) - np.array(ext.interpolate((s - 3) % L).coords[0])
                    t /= np.linalg.norm(t)
                    n = np.array([-t[1], t[0]]) * (1 if ext.is_ccw else -1)
                    if pave.distance(Point(p)) > 1.2:
                        s += 4
                        continue
                    ctr = p + n * (6.8 + 4.1)
                    hw = 5.2
                    r = Polygon([ctr + t * a * hw + n * b * 4.1 for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
                    plot = Polygon([ctr + t * a * (hw + 1.6) + n * b for a, b in ((-1, -9), (1, -9), (1, 10), (-1, 10))])
                    if part.contains(r.buffer(1.0)) and not any(plot.intersects(o) for o in used):
                        used.append(plot)
                        houses.append(dict(x=float(ctr[0]), z=float(ctr[1]), yaw=math.atan2(-n[0], -n[1]), rect=r, front=p, n=n))
                        s += rng.uniform(14.2, 16.5)
                    else:
                        s += 2.0
                continue
            if d in ("docks",) or (d == "estate" and part.area > 5200):
                # Big sheds or slab towers, turned to the longest side of the block.
                used = []
                r = np.asarray(part.minimum_rotated_rectangle.exterior.coords)
                a0 = math.atan2(*(r[1] - r[0])[::-1]) if np.linalg.norm(r[1] - r[0]) > np.linalg.norm(r[2] - r[1]) else math.atan2(*(r[2] - r[1])[::-1])
                shed = part.buffer(-5)
                want = 1 + int(part.area / 5200)
                for _ in range(160):
                    if len(used) >= want or shed.is_empty:
                        break
                    bx = shed.bounds
                    p = Point(rng.uniform(bx[0], bx[2]), rng.uniform(bx[1], bx[3]))
                    if d == "docks":
                        w, l = rng.uniform(20, 32), rng.uniform(34, 62)
                    else:
                        w, l = rng.uniform(13, 16), rng.uniform(30, 48)
                    k = affinity.rotate(box(p.x - l / 2, p.y - w / 2, p.x + l / 2, p.y + w / 2), math.degrees(a0) + (90 if rng.random() < 0.4 else 0), origin="centroid")
                    if shed.contains(k) and not any(k.distance(o) < 11 for o in used):
                        used.append(k)
                        if d == "docks":
                            add_building(k, float(rng.uniform(8, 12)), "warehouse", "shed", d, "shed")
                        else:
                            add_building(k, 3.0 * int(rng.integers(8, 15)), "council", "slab", d)
                yards.append((d, part.difference(unary_union(used).buffer(0.1)) if used else part))
                continue
            depth = {"downtown": 17, "midtown": 11.5, "oldtown": 9.5, "seafront": 12.5, "eastbank": 14, "estate": 10}[d]
            lo, hi = {"downtown": (18, 30), "midtown": (10, 19), "oldtown": (7, 13), "seafront": (12, 24), "eastbank": (14, 28), "estate": (16, 30)}[d]
            wmin = 2 * part.buffer(-0.1).area / max(1.0, part.length)
            if part.buffer(-depth * 1.05).is_empty:
                cells = [part] if part.area < 500 else []
                if not cells:
                    r = np.asarray(part.minimum_rotated_rectangle.exterior.coords)
                    ax = r[1] - r[0] if np.linalg.norm(r[1] - r[0]) > np.linalg.norm(r[2] - r[1]) else r[2] - r[1]
                    L = np.linalg.norm(ax)
                    ax = ax / L
                    nn = np.array([-ax[1], ax[0]])
                    ctr = np.array(part.centroid.coords[0])
                    cu, x = [], -L * 0.6
                    while x < L * 0.6:
                        cu.append(LineString([ctr + ax * x - nn * 300, ctr + ax * x + nn * 300]))
                        x += rng.uniform(lo, hi)
                    cells = [k for k in polygonize(unary_union([part.boundary] + cu)) if part.buffer(0.1).contains(k)]
            else:
                cells = quad_cells(part, depth, lo, hi)
                core = part.buffer(-depth - 7)
                if d == "downtown":
                    for k in polys(core):
                        if k.area > 420:
                            tw = k.buffer(-3).simplify(1.0)
                            for q2 in polys(tw):
                                if q2.area > 300:
                                    add_building(q2, 3.6 * int(rng.integers(14, 30)), "tower", "tower", d)
                yards.append((d, part.buffer(-depth)))
            open_n = 0
            skip = {"downtown": 0.05, "midtown": 0.09, "oldtown": 0.06, "seafront": 0.1, "eastbank": 0.12, "estate": 0.2}[d]
            run_h = int(rng.integers(*STOREYS[d], endpoint=True))
            for k in cells:
                if k.area < 26:
                    yards.append((d, k))
                    continue
                if rng.random() < skip and len(cells) > 5:
                    yards.append((d, k))
                    continue
                if rng.random() < 0.4:
                    run_h = int(rng.integers(*STOREYS[d], endpoint=True))
                fl = run_h
                if d == "downtown" and rng.random() < 0.25:
                    fl += int(rng.integers(3, 12))
                near_pave = k.distance(pave) < 1.5
                add_building(k, fl, "auto", "terrace", d, "slate" if d in ("midtown", "oldtown") and rng.random() < 0.8 else "flat")
print("buildings", len(buildings), "houses", len(houses))

# ---------------------------------------------------------------- final terrain
cen = np.vstack([np.column_stack([e["xz"], e["y"]]) for e in land_e])
dense = []
for e in land_e:
    s = np.arange(0, e["len"], 1.2)
    dense.append(np.column_stack([np.interp(s, e["s"], e["xz"][:, 0]), np.interp(s, e["s"], e["xz"][:, 1]), np.interp(s, e["s"], e["y"])]))
dense = np.vstack(dense)
tree = cKDTree(dense[:, :2])
cells_xz = np.column_stack([N.GX.ravel(), N.GZ.ravel()])
dist, idx = tree.query(cells_xz, k=6, distance_upper_bound=110.0)
hit = np.isfinite(dist[:, 0])
w = 1.0 / np.maximum(np.where(np.isfinite(dist), dist, 1e9), 0.3) ** 4
yy = np.append(dense[:, 2], 0.0)[idx]
road_h = (w * yy).sum(1) / w.sum(1)
road_d = dist[:, 0].reshape(NZ, NX)
road_h = np.where(hit, road_h, 0).reshape(NZ, NX)
corridor = shapely.contains_xy(paved.buffer(1.6), cells_xz[:, 0], cells_xz[:, 1]).reshape(NZ, NX)


def solve(fix_mask, fix_h, iters=420):
    delta = np.where(fix_mask, fix_h - T, 0.0)
    near = distance_transform_edt(~fix_mask, return_indices=True)
    d, (ii, jj) = near
    free = ~fix_mask & (d * RES < 95)
    x = np.where(free, delta[ii, jj] * np.clip(1 - d * RES / 95, 0, 1) ** 1.5, delta)
    for sg in (12, 6, 3):
        for _ in range(4):
            x = np.where(free, gaussian_filter(x, sg), delta)
    for _ in range(iters // 4):
        x = np.where(free, 0.25 * (np.roll(x, 1, 0) + np.roll(x, -1, 0) + np.roll(x, 1, 1) + np.roll(x, -1, 1)), delta)
    return T + x


H = solve(corridor, road_h, 160)
# Pads: flat ground below houses, venues and stations.
fix = corridor.copy()
fh = np.where(corridor, road_h, 0.0)


def pad(poly, y):
    m = shapely.contains_xy(poly, cells_xz[:, 0], cells_xz[:, 1]).reshape(NZ, NX) & ~corridor
    fix[m] = True
    fh[m] = y


for q in places:
    q["y"] = float(N.sample(H, [(q["x"] + math.sin(q["yaw"]) * (q["d"] / 2 + 1), q["z"] + math.cos(q["yaw"]) * (q["d"] / 2 + 1))])[0]) + 0.1
    pad(q["rect"].buffer(1.0), q["y"] - 0.1)
for h in houses:
    y = float(np.clip(N.sample(H, [(h["x"], h["z"])])[0], N.sample(H, [h["front"]])[0] - 1.1, N.sample(H, [h["front"]])[0] + 1.6))
    h["y"] = y
    pad(h["rect"].buffer(1.6), y)
_lm = os.path.join(os.path.dirname(os.path.abspath(__file__)), "landmarks.json")
for m in (json.load(open(_lm)) if os.path.exists(_lm) else []):
    if m.get("flat"):
        cy, sy = math.cos(m["yaw"]), math.sin(m["yaw"])
        r = Polygon([(m["x"] + cy * a * m["w"] / 2 + sy * b * m["d"] / 2, m["z"] - sy * a * m["w"] / 2 + cy * b * m["d"] / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        pad(r.buffer(1.0), float(m.get("y", N.sample(H, [(m["x"], m["z"])])[0])))
H = solve(fix, fh)
print("terrain ok, range", H.min(), H.max())


def hy(x, z):
    return float(N.sample(H, [(x, z)])[0])


# ---------------------------------------------------------------- trims, lights, bus
def corner_trim(e, n):
    """Distance from node n where the edge is clear of the other roads of the node."""
    others = [o for o in E if o is not e and n in (o["a"], o["b"])]
    if not others:
        return 9.0
    u = unary_union([o["line"].intersection(Point(g.nodes[n]).buffer(60)).buffer(o["half"] + 2.6) for o in others])
    rev = e["b"] == n
    for t in np.arange(4.0, min(34.0, e["len"] * 0.46), 0.75):
        s = e["len"] - t if rev else t
        p, q = e["line"].interpolate(s - 0.5), e["line"].interpolate(s + 0.5)
        d = np.array([q.x - p.x, q.y - p.y]); d /= np.linalg.norm(d)
        c = np.array(e["line"].interpolate(s).coords[0])
        m = np.array([-d[1], d[0]]) * e["half"]
        if not u.intersects(LineString([c - m, c + m])):
            return float(t)
    return float(min(34.0, e["len"] * 0.46))


for e in E:
    e["trim"] = [corner_trim(e, e["a"]), corner_trim(e, e["b"])]
adj = {n: [] for n in range(len(g.nodes))}
for k, e in enumerate(E):
    adj[e["a"]].append(k)
    adj[e["b"]].append(k)
ring_nodes = {n for e in E if e["name"] == "The Circus" for n in (e["a"], e["b"])}
lights = [n for n in adj if len(adj[n]) >= 3 and n not in ring_nodes and sum(E[k]["cls"] == "main" for k in adj[n]) >= 2
          and district(*g.nodes[n]) in ("downtown", "midtown", "seafront", "eastbank", "oldtown") and all(E[k]["len"] > 38 for k in adj[n])]


def node_of(k):
    p = P[k]
    return min(range(len(g.nodes)), key=lambda i: (g.nodes[i][0] - p[0]) ** 2 + (g.nodes[i][1] - p[1]) ** 2)


def path(a, b, avoid=()):
    dist_, prev, q = {a: 0}, {}, [(0, a)]
    while q:
        d, n = heapq.heappop(q)
        if n == b:
            break
        if d > dist_[n]:
            continue
        for k in adj[n]:
            e = E[k]
            if e["dead"] or e["cls"] == "lane" or k in avoid:
                continue
            m = e["b"] if e["a"] == n else e["a"]
            c = d + e["len"] * (1.0 if e["cls"] == "main" else 1.6)
            if c < dist_.get(m, 1e18):
                dist_[m] = c
                prev[m] = (n, k)
                heapq.heappush(q, (c, m))
    out = []
    while b != a:
        n, k = prev[b]
        out.append((k, 1 if E[k]["a"] == n else 0))
        b = n
    return out[::-1]


bus_edges, last = [], None
stops_via = ["Q5", "E5", "B5", "M4", "M5", "M2", "M1", "B3", "B2", "B1", "E1", "Q1", "N2", "N1", "H1", "H2", "I3", "I4", "S2", "Q5"]
for a, b in zip(stops_via, stops_via[1:]):
    seg = path(node_of(a), node_of(b), avoid=() if last is None else (last,))
    bus_edges += seg
    last = bus_edges[-1][0]
bus_len = sum(E[k]["len"] for k, _f in bus_edges)
print("bus loop m", round(bus_len), "lights", len(lights))
