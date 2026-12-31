import sys, numpy as np, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import layout as L, network as N
def fill(ax, p, **k):
    for q in L.polys(p):
        v = [np.asarray(q.exterior.coords)] + [np.asarray(i.coords) for i in q.interiors]
        from matplotlib.path import Path
        from matplotlib.patches import PathPatch
        ax.add_patch(PathPatch(Path.make_compound_path(*[Path(x) for x in v]), lw=0, **k))
def draw(name, box=None, dpi=70, size=(18, 13.5)):
    fig, ax = plt.subplots(figsize=size)
    ls = matplotlib.colors.LightSource(315, 40)
    ax.imshow(ls.shade(np.maximum(L.H, -3), cmap=plt.cm.gist_earth, vert_exag=2, dx=2, dy=2, vmin=-25, vmax=110), extent=(N.X0, N.X1, N.Z1, N.Z0))
    fill(ax, N.river, color="#3a6a9a")
    for d, f in L.zones:
        if d in ("park", "wood"): fill(ax, f, color="#3a8a3a", alpha=0.4)
    fill(ax, L.pave, color="#c8c8c0"); fill(ax, L.road, color="#333338")
    cm = {"terrace": "#b5654a", "tower": "#5a6fd0", "shed": "#8a8a5a", "slab": "#a08a80"}
    for b in L.buildings: ax.fill(*b["poly"].exterior.xy, color=cm[b["kind"]], ec="k", lw=0.3)
    for h in L.houses: ax.fill(*h["rect"].exterior.xy, color="#e8d0a0", ec="k", lw=0.3)
    for q in L.places: ax.fill(*q["rect"].exterior.xy, color="magenta"); ax.text(q["x"], q["z"], q["name"], fontsize=8)
    ax.plot(*L.rail.xy, color="orange", lw=2)
    for s in L.stations: ax.plot(*s["c"], "ws"); ax.text(*s["c"], s["name"], color="w")
    for e in L.E:
        if e["bridge"]: ax.plot(*e["line"].xy, color="#333338", lw=6)
    for k, f in L.bus_edges: ax.plot(*L.E[k]["line"].xy, color="red", lw=1)
    for n in L.lights: ax.plot(*L.g.nodes[n], "g.", ms=5)
    b = box or (N.X0 + 130, N.X1 - 110, N.Z1 - 130, N.Z0 + 130)
    ax.set_xlim(b[0], b[1]); ax.set_ylim(b[2], b[3]); ax.axis("off"); plt.tight_layout(); plt.savefig(name, dpi=dpi); plt.close()
o = sys.argv[1]
draw(o + "/all.png"); draw(o + "/west.png", (-520, 80, 180, -300)); draw(o + "/east.png", (380, 960, 480, 60))
