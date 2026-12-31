"""World bake. Run: python3 tools/world/bake.py  -> world/world.json, height.bin, map.png (and geo.bin from geometry.py)."""
import json, math, os, sys
import numpy as np
import shapely
from shapely.geometry import Point, LineString, Polygon
from shapely.ops import unary_union
import network as N
import layout as L
from layout import E, g, adj, hy, frontage, land, road, pave, river

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "world")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(5)
R = lambda v: round(float(v), 3)


def ey(e, s):
    return float(np.interp(s, e["s"], e["y"]))


def yaw_of(d):           # node faces -Z along d
    return math.atan2(-d[0], -d[1])


def edge_dir(e, s):
    p, q = e["line"].interpolate(max(0, s - 1)), e["line"].interpolate(min(e["len"], s + 1))
    d = np.array([q.x - p.x, q.y - p.y])
    return d / np.linalg.norm(d)


def nearest_edge(x, z):
    p = Point(x, z)
    k = min(range(len(E)), key=lambda i: E[i]["line"].distance(p) + (1000 if E[i]["bridge"] else 0))
    return k, E[k]["line"].project(p)


W = {"x0": N.X0, "z0": N.Z0, "res": N.RES, "nx": N.NX, "nz": N.NZ}
W["nodes"] = [[R(p[0]), R(L.node_y[i]), R(p[1])] for i, p in enumerate(g.nodes)]
W["edges"] = [dict(a=e["a"], b=e["b"], cls=e["cls"], name=e["name"], bridge=e["bridge"], half=e["half"], pave=e["pave"], dead=bool(e["dead"]), trim=[R(t) for t in e["trim"]],
                   pts=[R(v) for p, y in zip(e["xz"], e["y"]) for v in (p[0], y, p[1])]) for e in E]
lights = []
for n in L.lights:
    ks = sorted(adj[n], key=lambda k: E[k]["cls"] != "main")
    ang = []
    for k in ks:
        e = E[k]
        d = edge_dir(e, 6 if e["a"] == n else e["len"] - 6)
        ang.append(math.atan2(d[1], d[0]) % math.pi)
    grp = [0 if min(abs(a - ang[0]), math.pi - abs(a - ang[0])) < math.pi / 4 else 1 for a in ang]
    if len(set(grp)) == 1:
        grp[-1] = 1
    lights.append(dict(node=n, edges=ks, axis=grp, parity=len(lights) % 2))
W["lights"] = lights
W["rail"] = dict(y=L.RAIL_Y, pts=[R(v) for p in L.rail.coords for v in p], platform_half=L.PLAT, stair_run=L.RUN,
                 stations=[dict(name=t["name"], s=R(t["s"]), x=R(t["c"][0]), z=R(t["c"][1]), dx=R(t["d"][0]), dz=R(t["d"][1]), ends=t["ends"],
                                stairs=[[R(v) for v in (t["c"] + t["d"] * en * (L.PLAT + L.RUN) + np.array([-t["d"][1], t["d"][0]]) * sd * 7.35)] + [R(hy(*(t["c"] + t["d"] * en * (L.PLAT + L.RUN + 1) + np.array([-t["d"][1], t["d"][0]]) * sd * 7.35)))]
                                        for sd, en in zip((-1, 1), t["ends"])]) for t in L.stations])
# Bus: closed loop, one stop about each 330 m, on the left side.
stops, run, nxt = [], 0.0, 90.0
bus_set = {k for k, _ in L.bus_edges}
for i, (k, fwd) in enumerate(L.bus_edges):
    e = E[k]
    while nxt < run + e["len"]:
        s = nxt - run
        lo, hi = max(e["trim"]) + 20, e["len"] - max(e["trim"]) - 20
        if e["bridge"] or e["name"] == "The Circus" or hi < lo:
            nxt = run + e["len"] + 1.0
            break
        s = min(max(s, lo), hi)
        se = s if fwd else e["len"] - s
        f, n = frontage(e, se, 1 if fwd else -1, 0.0)
        d = edge_dir(e, se) * (1 if fwd else -1)
        stops.append(dict(seg=i, s=R(s), x=R(f[0]), y=R(ey(e, se) + 0.1), z=R(f[1]), yaw=R(yaw_of(d)), name=e["name"]))
        nxt = run + s + 330.0
        break
    run += e["len"]
W["bus"] = dict(route=[[k, f] for k, f in L.bus_edges], stops=stops, length=R(run))
W["places"] = [dict(name=q["name"], x=R(q["x"]), y=R(q["y"]), z=R(q["z"]), yaw=R(q["yaw"]), w=q["w"], d=q["d"], street=q["street"]) for q in L.places]
num = {}
W["homes"] = []
for h in L.houses:
    k, s = nearest_edge(*h["front"])
    nm = E[k]["name"]
    num[nm] = num.get(nm, 0) + 1
    h["number"], h["street"] = num[nm], nm
    W["homes"].append([R(h["x"]), R(h["y"]), R(h["z"]), R(h["yaw"]), num[nm], nm])
# Parking at the kerb. pos is on the road surface.
bld = shapely.STRtree([b["poly"] for b in L.buildings])
park = []
stop_pts = [Point(s["x"], s["z"]) for s in stops]
for k, e in enumerate(E):
    if e["bridge"] or e["cls"] == "lane" or e["name"] == "The Circus":
        continue
    for side in (1, -1):
        s = e["trim"][0] + 9
        while s < e["len"] - e["trim"][1] - 9:
            f, n = frontage(e, s, side, 0)
            p = f - n * (e["pave"] + 0.35)
            if all(Point(p).distance(q) > 16 for q in stop_pts) and rng.random() < 0.5:
                d = edge_dir(e, s) * side
                park.append([R(p[0]), R(ey(e, s) + 0.1), R(p[1]), R(yaw_of(d))])
            s += 6.6
W["parking"] = park
# Shops.
shops = []


def shop(kind, k, s, side, off, face):
    e = E[k]
    f, n = frontage(e, s, side, 0)
    p = f + n * off
    shops.append(dict(type=kind, x=R(p[0]), y=R(ey(e, s) + (0.1 if kind != "kebab" else 0.0)), z=R(p[1]), yaw=R(math.atan2(face * n[0], face * n[1])), street=e["name"]))


def spots(dist, wall):
    out = []
    for k, e in enumerate(E):
        if e["bridge"] or e["cls"] == "lane" or e["name"] == "The Circus" or e["len"] < 60:
            continue
        for s in np.arange(e["trim"][0] + 14, e["len"] - e["trim"][1] - 14, 6.0):
            for side in (1, -1):
                f, n = frontage(e, s, side, 0)
                if district(*f) not in dist or any(Point(f).distance(q) < 14 for q in stop_pts) or any(math.hypot(f[0] - o["x"], f[1] - o["z"]) < 90 for o in shops):
                    continue
                if wall:
                    t = np.array([-n[1], n[0]])
                    if any(len(bld.query(Point(f + n * 1.6 + t * u), predicate="within")) == 0 for u in (-2.2, 0, 2.2)):
                        continue
                out.append((k, float(s), side))
    return out


district = N.district
for kind, dists, wall in [("kebab", ("downtown",), 0), ("kebab", ("seafront",), 0), ("kebab", ("suburb",), 0), ("kebab", ("midtown",), 0), ("kebab", ("eastbank",), 0),
                          ("offy", ("downtown",), 1), ("offy", ("midtown",), 1), ("offy", ("oldtown",), 1), ("offy", ("seafront",), 1), ("offy", ("eastbank",), 1),
                          ("atm", ("downtown",), 1), ("atm", ("midtown",), 1), ("atm", ("seafront",), 1), ("atm", ("eastbank",), 1), ("atm", ("oldtown",), 1),
                          ("taxi", ("downtown",), 0), ("taxi", ("midtown",), 0), ("taxi", ("seafront",), 0), ("taxi", ("eastbank",), 0), ("taxi", ("oldtown",), 0)]:
    c = spots(dists, wall)
    if not c:
        print("no spot for", kind, dists)
        continue
    k, s, side = c[rng.integers(len(c))]
    if kind == "kebab":            # a food van at the kerb. The hatch faces the pavement.
        shop(kind, k, s, side, -(E[k]["pave"] - 0.25), 1)
    elif kind == "taxi":
        shop(kind, k, s, side, -(E[k]["pave"] - 0.5), 1)
    else:                          # against a wall, faces the road
        shop(kind, k, s, side, 0.1, -1)
for t in L.stations:
    for sd, en in zip((-1, 1), t["ends"]):
        n = np.array([-t["d"][1], t["d"][0]])
        p = t["c"] + t["d"] * en * (L.PLAT + L.RUN + 1.5) + n * sd * 5.2
        face = t["d"] * en
        shops.append(dict(type="ticket", x=R(p[0]), y=R(hy(*p) + 0.05), z=R(p[1]), yaw=R(math.atan2(face[0], face[1])), street=t["name"]))
W["shops"] = shops
loot = []
for k, e in enumerate(E):
    if e["bridge"] or e["pave"] == 0:
        continue
    for s in np.arange(e["trim"][0] + 6, e["len"] - e["trim"][1] - 6, 45):
        side = 1 if rng.random() < 0.5 else -1
        f, n = frontage(e, s + rng.uniform(0, 5), side, -0.6)
        loot.append([R(f[0]), R(ey(e, s) + 0.12), R(f[1])])
W["loot"] = loot
alley = []
for d, y in L.yards:
    for q in L.polys(y):
        if q.area > 60:
            p = q.representative_point()
            alley.append([R(p.x), R(hy(p.x, p.y)), R(p.y)])
W["alleys"] = alley
DN = ["sea", "downtown", "midtown", "docks", "seafront", "oldtown", "estate", "hill", "eastbank", "suburb", "river", "park", "wood"]
W["district_names"] = DN
step = 4
gx, gz = N.gx[::step], N.gz[::step]
pw = {d: unary_union([f for q, f in L.zones if q == d]) for d in ("park", "wood")}
grid = np.zeros((len(gz), len(gx)), np.uint8)
for j, z in enumerate(gz):
    for i, x in enumerate(gx):
        if N.d_coast[j * step, i * step] <= 0:
            continue
        grid[j, i] = DN.index(district(x, z))
for d in ("park", "wood"):
    MX, MZ = np.meshgrid(gx, gz)
    grid[shapely.contains_xy(pw[d], MX, MZ)] = DN.index(d)
W["district_res"] = N.RES * step
W["district_nx"], W["district_nz"] = len(gx), len(gz)
W["props"], W["landmarks"] = {}, []


def draw_map(path):
    from PIL import Image, ImageDraw
    k = 2
    w, h = int(N.X1 - N.X0) * k, int(N.Z1 - N.Z0) * k
    from scipy.ndimage import zoom
    hh = L.H
    gyx, gyz = np.gradient(hh, N.RES)
    sh = np.clip(0.9 - (gyx + gyz) * 0.9, 0.55, 1.25)
    base = np.where(hh[..., None] < 0.05, [[[26, 44, 78]]], [[[44, 58, 46]]]).astype(float)
    sand = (hh > 0.05) & (hh < 2.2)
    base[sand] = [98, 90, 64]
    base = np.clip(base * np.where(hh < 0.05, 1, sh)[..., None], 0, 255).astype(np.uint8)
    im = Image.fromarray(base).resize((w, h), Image.BICUBIC)
    d = ImageDraw.Draw(im)
    def pt(c): return [((x - N.X0) * k, (z - N.Z0) * k) for x, z in c]
    def fill(p, col, hole=None):
        for q in L.polys(p):
            d.polygon(pt(q.exterior.coords), fill=col)
    fill(river, (26, 44, 78))
    zc = {"downtown": (58, 58, 82), "midtown": (66, 56, 58), "docks": (62, 60, 48), "seafront": (72, 62, 50), "oldtown": (70, 52, 64), "estate": (64, 52, 48), "eastbank": (52, 62, 66), "suburb": (50, 70, 50), "park": (40, 92, 46), "wood": None}
    for q, f in L.zones:
        if zc.get(q):
            fill(f, zc[q])
    for b in L.buildings:
        fill(b["poly"], tuple(int(v * 1.35) for v in zc[b["dist"]]))
    for q in L.houses:
        fill(q["rect"], (92, 104, 80))
    for q in L.places:
        fill(q["rect"], (120, 60, 110))
    for e in sorted(E, key=lambda e: e["cls"] == "main"):
        c = pt(e["line"].coords)
        d.line(c, fill=(24, 24, 30), width=int(e["half"] * 2 * k + 5), joint="curve")
    for e in sorted(E, key=lambda e: e["cls"] == "main"):
        c = pt(e["line"].coords)
        d.line(c, fill=(214, 196, 150) if e["cls"] == "main" else (150, 152, 162), width=int(e["half"] * 2 * k - 2), joint="curve")
        for q in (c[0], c[-1]):
            r = e["half"] * k - 1
            d.ellipse((q[0] - r, q[1] - r, q[0] + r, q[1] + r), fill=(214, 196, 150) if e["cls"] == "main" else (150, 152, 162))
    d.line(pt(L.rail.coords), fill=(20, 20, 20), width=9)
    d.line(pt(L.rail.coords), fill=(240, 150, 40), width=4)
    im.save(path)


def write():
    json.dump(W, open(os.path.join(OUT, "world.json"), "w"), separators=(",", ":"))
    with open(os.path.join(OUT, "height.bin"), "wb") as f:
        import shapely
        wet = shapely.contains_xy(river.buffer(-1.0), N.GX.ravel(), N.GZ.ravel()).reshape(L.H.shape)
        f.write(np.where(wet, -7.0, L.H).astype("<f2").tobytes())
        f.write(grid.tobytes())
    draw_map(os.path.join(OUT, "map.png"))


if __name__ == "__main__":
    write()
    print({k: len(v) for k, v in W.items() if hasattr(v, "__len__")}, "stops", len(stops), [s["name"] for s in stops])
    os.system("ls -la " + OUT)
