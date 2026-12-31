#!/usr/bin/env python3
"""Bakes all world textures into textures/. Deterministic. Needs numpy and Pillow.

  python3 tools/make_textures.py [name ...]     (no name = everything)

Outputs, per material:
  <name>_a.webp  RGB albedo (sRGB, cavity shading baked in), A = height (ground), opacity (cards)
  <name>_n.jpg   R, G = normal xy (OpenGL, +Y = image up), B = roughness. 4:4:4 so that the normals keep their detail.
  facades_*, shops_*  = atlases that Godot imports as Texture2DArray. Facade alpha: 0 wall (takes the tint),
  0.1 trim (no tint), 1 glass. Shop alpha = emission mask. rooms.webp = interiors behind the windows.
If tools/textures_src/<name>_{diff,nor_gl,arm}.jpg exist, that photo is used in place of the procedural base.
"""
import math, os, sys, zlib
from multiprocessing import Pool
import numpy as np
from PIL import Image, ImageDraw, ImageFile, ImageFilter, ImageFont

ImageFile.MAXBLOCK = 1 << 25      # lets libjpeg optimise large pages

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "textures")
SRC = os.path.join(ROOT, "tools", "textures_src")
F = np.float32

# ------------------------------------------------------------------ toolkit


def rng(name):
	return np.random.default_rng(zlib.crc32(str(name).encode()))


def noise(h, w, fmin, fmax, beta, seed, ax=1.0, ay=1.0):
	"""Tileable spectral noise, mean 0, std 1. Frequencies in cycles per tile.
	ay < 1 stretches the pattern vertically, ax < 1 horizontally."""
	r = rng(seed)
	s = np.fft.rfft2(r.standard_normal((h, w)).astype(F))
	fy = np.fft.fftfreq(h, 1.0 / h)[:, None] / ay
	fx = np.fft.rfftfreq(w, 1.0 / w)[None, :] / ax
	q = np.sqrt(fx * fx + fy * fy)
	g = np.where((q >= fmin) & (q <= fmax), np.maximum(q, 1e-3) ** -beta, 0.0)
	o = np.fft.irfft2(s * g, (h, w)).astype(F)
	return (o - o.mean()) / (o.std() + 1e-9)


def blur(a, sy, sx=None):
	"""Periodic gaussian blur, sigma in px."""
	sx = sy if sx is None else sx
	h, w = a.shape
	fy = np.fft.fftfreq(h)[:, None]
	fx = np.fft.rfftfreq(w)[None, :]
	g = np.exp(-2 * math.pi ** 2 * ((fy * sy) ** 2 + (fx * sx) ** 2))
	return np.fft.irfft2(np.fft.rfft2(a) * g, (h, w)).astype(F)


def sst(a, b, x):
	t = np.clip((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)


def mix(a, b, m):
	"""Blend colour image a to colour (or image) b with mask m."""
	return a + (np.asarray(b, F) - a) * m[..., None]


def col(*c):
	return np.array(c, F) / 255.0


def worley(n, cx, cy, seed, jitter=0.9, warp=None):
	"""Tileable cell noise: F1, F2 (in cells) and a random number per cell (0..1, 3 channels)."""
	r = rng(seed)
	px, py = r.random((cy, cx)).astype(F), r.random((cy, cx)).astype(F)
	rnd = r.random((cy, cx, 3)).astype(F)
	y, x = np.mgrid[0:n, 0:n].astype(F)
	x = x / n * cx
	y = y / n * cy
	if warp is not None:
		x = (x + warp[0]) % cx
		y = (y + warp[1]) % cy
	ix, iy = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
	f1 = np.full((n, n), 9, F)
	f2 = np.full((n, n), 9, F)
	bi = np.zeros((n, n), np.int32)
	for dy in (-1, 0, 1):
		for dx in (-1, 0, 1):
			gx, gy = ix + dx, iy + dy
			k = (gy % cy) * cx + gx % cx
			d = np.hypot(gx + 0.5 + (px.ravel()[k] - 0.5) * jitter - x, gy + 0.5 + (py.ravel()[k] - 0.5) * jitter - y)
			near = d < f1
			f2 = np.where(near, f1, np.minimum(f2, d))
			bi = np.where(near, k, bi)
			f1 = np.where(near, d, f1)
	return f1, f2, rnd.reshape(-1, 3)[bi]


def cracks(n, cells, seed, width=0.03, cover=0.5):
	"""Mask of irregular crack lines, broken up by noise."""
	w = [noise(n, n, cells * .5, cells * 14, 1.6, seed + k) * 0.10 for k in ("wx", "wy")]
	f1, f2, _ = worley(n, cells, cells, seed + "c", 1.0, w)
	v = width * (0.6 + 0.4 * np.clip(noise(n, n, 3, 20, 1, seed + "v"), -1, 1))
	m = 1 - sst(v * 0.4, v, f2 - f1)
	return m * sst(0.15, 0.6, noise(n, n, 1, 6, 1, seed + "m") + (cover - 0.5) * 4)


def normal(h, dx, dy, strength=1.0):
	gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * dx) * strength
	gy = (np.roll(h, 1, 0) - np.roll(h, -1, 0)) / (2 * dy) * strength   # image up = +Y
	l = 1.0 / np.sqrt(gx * gx + gy * gy + 1)
	return -gx * l, -gy * l


def u8(a):
	return (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)


IMPORT_2D = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=%s
compress/normal_map=2
mipmaps/generate=true
roughness/mode=1
process/fix_alpha_border=true
detect_3d/compress_to=0
"""
IMPORT_ARR = """[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[params]

compress/mode=2
compress/high_quality=%s
mipmaps/generate=true
slices/horizontal=%d
slices/vertical=%d
"""


def write(img, name, q=85, slices=None):
	hq = "false" if "_a." in name else "true"      # BC1/BC3 for colour (small, quick to import), BC7 for normals
	p = os.path.join(OUT, name)
	if name.endswith(".jpg"):
		img.save(p, quality=q, subsampling=0, optimize=True)
	else:
		img.save(p, quality=q, method=4, alpha_quality=80, exact=True)
	imp = p + ".import"
	if not os.path.exists(imp):      # keep the uid that Godot adds
		with open(imp, "w") as f:
			f.write(IMPORT_ARR % (hq, *slices) if slices else IMPORT_2D % hq)


def shade(alb, h, dx, dy, ao=0.6, top=0.0):
	"""Bake cavity occlusion, and shadow below overhangs (light from above), into the albedo."""
	o = 0
	for m, k in ((0.012, 26.0), (0.05, 7.0), (0.16, 2.0)):
		o = o + np.clip(blur(h, m / dy, m / dx) - h, 0, 1) * k
	f = 1 - ao * np.clip(o, 0, 1)
	if top > 0:
		s = np.zeros_like(h)
		for d in np.linspace(0.012, 0.36, 14):
			s = np.maximum(s, sst(0.0, 0.03, np.roll(h, int(d / dy), 0) - h - d * 0.65))
		f = f * (1 - top * blur(s.astype(F), 0.008 / dy, 0.008 / dx))
	return alb * f[..., None]


def save_mat(name, alb, h, rough, size, strength=1.0, ao=0.6, q=75, alpha=None, qn=76):
	n = alb.shape[0]
	d = size / n
	src = [os.path.join(SRC, "%s_%s.jpg" % (name, s)) for s in ("diff", "nor_gl", "arm")]
	if all(os.path.exists(p) for p in src):
		im = [np.asarray(Image.open(p).convert("RGB").resize((n, n), Image.LANCZOS), F) / 255 for p in src]
		photo = im[0] * (0.5 + 0.5 * im[2][..., :1])
		alb = photo * np.clip(alb.mean() / max(photo.mean(), 1e-3), 0.55, 1.5)      # same brightness as the generated set
		nx, ny, rough = im[1][..., 0] * 2 - 1, im[1][..., 1] * 2 - 1, im[2][..., 1]
		h = blur(im[0].mean(-1), 2)
	else:
		alb = shade(alb, h, d, d, ao)
		nx, ny = normal(h, d, d, strength)
	if alpha is None:
		lo, hi = np.percentile(h, (1, 99))
		alpha = (h - lo) / (hi - lo + 1e-9)
	write(Image.fromarray(u8(np.dstack([alb, alpha])), "RGBA"), name + "_a.webp", q)
	nm = Image.fromarray(u8(np.dstack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, rough])), "RGB")
	if name in ("grass", "dirt", "sand", "gravel", "concrete"):      # soft surfaces: half size is enough, the exe stays smaller
		nm = nm.resize((n // 2, n // 2), Image.BOX)
	write(nm, name + "_n.jpg", qn)


def spots(n, count, r0, r1, seed, soft=1.0):
	"""Round-ish blobs (gum, screws, pebbles) as a mask. Radii in px. Tileable."""
	r = rng(seed)
	m = np.zeros((n, n), F)
	for _ in range(count):
		cx, cy = r.random(2) * n
		a = r.uniform(r0, r1)
		b = a * r.uniform(0.7, 1.0)
		k = int(a + 3)
		yy, xx = np.mgrid[-k:k + 1, -k:k + 1].astype(F)
		t = r.random() * 3.14
		u, v = (xx * math.cos(t) + yy * math.sin(t)) / a, (yy * math.cos(t) - xx * math.sin(t)) / b
		g = np.clip((1 - np.hypot(u, v)) * a / soft, 0, 1) * r.uniform(0.6, 1)
		iy, ix = (np.arange(-k, k + 1) + int(cy)) % n, (np.arange(-k, k + 1) + int(cx)) % n
		m[np.ix_(iy, ix)] = np.maximum(m[np.ix_(iy, ix)], g)
	return m


def wrapped(n, ss, fn, mode="RGBA", bg=(0, 0, 0, 0)):
	"""Draw with Pillow on a larger page, then fold the margins so that the result tiles."""
	m = n // 8
	im = Image.new(mode, ((n + 2 * m) * ss, (n + 2 * m) * ss), bg)
	fn(ImageDraw.Draw(im), n * ss, m * ss)
	im = im.resize((n + 2 * m, n + 2 * m), Image.LANCZOS)
	return np.asarray(im, F) / 255, m


def fold(a, m):
	"""Alpha-composite the four margins of an RGBA page onto the opposite sides."""
	n = a.shape[0] - 2 * m
	o = np.zeros((n, n, 4), F)
	for sy in (-1, 1, 0):
		for sx in (-1, 1, 0):
			p = np.zeros((n, n, 4), F)
			y0, x0 = m + sy * n, m + sx * n
			ya, yb = max(y0, 0), min(y0 + n, n + 2 * m)
			xa, xb = max(x0, 0), min(x0 + n, n + 2 * m)
			p[ya - y0:yb - y0, xa - x0:xb - x0] = a[ya:yb, xa:xb]
			al = p[..., 3:4]
			o[..., :3] = o[..., :3] * (1 - al) + p[..., :3] * al
			o[..., 3:4] = np.maximum(o[..., 3:4], al)
	return o


def leaf_poly(x, y, ang, ln, wd, lobes=0):
	"""Outline of one leaf, base at x, y."""
	pts = []
	for s in (1, -1):
		rg = np.linspace(0, 1, 8 if not lobes else 13)
		rg = rg if s == 1 else rg[::-1]
		for t in rg:
			w = math.sin(math.pi * min(t ** 0.75, 1.0)) * wd * 0.5
			if lobes:
				w *= 0.72 + 0.4 * abs(math.sin(t * math.pi * lobes))
			a, b = t * ln, w * s
			pts.append((x + a * math.cos(ang) - b * math.sin(ang), y + a * math.sin(ang) + b * math.cos(ang)))
	return pts


def litter(alb, h, n, count, seed, size=(9, 20)):
	"""Scatter autumn leaves on a ground texture."""
	r = rng(seed)
	pal = [(150, 92, 34), (120, 62, 24), (168, 122, 44), (92, 58, 28), (110, 96, 40), (134, 48, 26)]

	def dr(d, N, m):
		k = N / n
		for _ in range(count):
			x, y = r.random(2) * N + m
			a, l = r.random() * 6.3, r.uniform(*size) * k
			c = np.array(pal[r.integers(6)]) * r.uniform(0.6, 1.1)
			d.polygon(leaf_poly(x, y, a, l, l * r.uniform(0.45, 0.7), int(r.integers(0, 4))), fill=tuple(int(v) for v in c) + (255,))
			d.line([(x, y), (x + l * math.cos(a), y + l * math.sin(a))], fill=tuple(int(v * 0.6) for v in c) + (255,), width=int(k))
	o = fold(*wrapped(n, 2, dr))
	m = o[..., 3]
	return mix(alb, o[..., :3], m), h + m * 0.004


# ------------------------------------------------------------------ ground


def g_asphalt():
	n, s = 1024, "asph"
	fine, mid, big = noise(n, n, 150, 512, 0, s + "f"), noise(n, n, 20, 150, 0.8, s + "m"), noise(n, n, 1, 10, 1.2, s + "b")
	f1, _, id_ = worley(n, 190, 190, s + "agg", 0.9)
	stone = sst(0.5, 0.25, f1)
	t = 0.300 + 0.018 * big + 0.012 * mid + 0.012 * fine
	alb = np.dstack([t, t * 1.0, t * 1.03])
	tone = 0.8 + 0.75 * id_[..., 0] ** 2.2
	alb = mix(alb, alb * tone[..., None] * (0.94 + 0.12 * id_), stone * 0.75)
	alb = alb * (1 - 0.16 * sst(0.6, 2.2, noise(n, n, 2, 24, 1.6, s + "oil")))[..., None]
	drops = spots(n, 26, 5, 22, s + "drip", 6)
	alb = alb * (1 - 0.3 * drops)[..., None]
	gum = spots(n, 60, 2.5, 5, s + "gum", 1.2)
	alb = mix(alb, col(118, 116, 112), gum * 0.4)
	cr = cracks(n, 4, s + "cr", 0.018, 0.33)
	alb = alb * (1 - 0.55 * cr)[..., None]
	h = 0.0022 * stone * (0.5 + id_[..., 1]) + 0.0006 * mid - 0.005 * cr + 0.0012 * gum
	r = 0.80 + 0.03 * mid - 0.12 * drops - 0.08 * stone * id_[..., 2]
	save_mat("asphalt", alb, h, r, 3.0, 1.3, 0.5, 80)


def g_asphalt_worn():
	n, s = 1024, "worn"
	d = 5.0 / n
	y, x = np.mgrid[0:n, 0:n].astype(F) * d
	fine, mid, big = noise(n, n, 150, 512, 0, s + "f"), noise(n, n, 20, 150, 0.8, s + "m"), noise(n, n, 1, 10, 1.2, s + "b")
	t = 0.335 + 0.03 * big + 0.018 * mid + 0.03 * fine
	alb = np.dstack([t * 1.02, t, t * 0.985])
	h = 0.0012 * mid + 0.0007 * fine
	r = 0.84 + 0.02 * mid
	wob = noise(n, n, 3, 40, 1.2, s + "wob") * 0.012
	for x0, y0, x1, y1, tone, dh in ((0.4, 0.5, 1.9, 1.35, 0.66, 0.004), (2.7, 1.9, 4.6, 2.55, 0.78, -0.004), (1.1, 3.1, 2.0, 4.7, 0.58, 0.005), (3.35, 3.6, 4.3, 4.35, 0.9, -0.006)):
		e = np.minimum(np.minimum(x - x0, x1 - x), np.minimum(y - y0, y1 - y)) + wob
		m = sst(-0.004, 0.006, e)
		seam = np.exp(-(e / 0.022) ** 2)
		alb = alb * (1 + (tone - 1) * m)[..., None]
		alb = alb * (1 - 0.55 * seam * (0.7 + 0.3 * np.clip(mid, -1, 1)))[..., None]
		r = r - 0.25 * seam
		h = h + dh * m + 0.002 * seam
	al = cracks(n, 15, s + "al", 0.05, 0.28)
	cr = cracks(n, 3, s + "cr", 0.016, 0.62)
	alb = alb * (1 - 0.6 * np.maximum(al * 0.8, cr))[..., None]
	h = h - 0.006 * np.maximum(al, cr)
	tar = sst(0.022, 0.012, np.abs(((x + wob * 4 + 0.12 * np.sin(y * 2 * math.pi / 5 * 2)) % 5) - 2.35))
	alb = mix(alb, col(34, 34, 37), tar * 0.85)
	r = r * (1 - 0.55 * tar)
	h = h + 0.003 * tar
	pot = sst(1.5, 1.9, noise(n, n, 2, 14, 1.1, s + "pot"))
	alb = mix(alb, np.dstack([0.27 + 0.10 * fine] * 3) * col(265, 250, 232), pot * 0.8)
	h = h - 0.014 * pot
	alb, h = litter(alb, h, n, 16, s + "lf", (8, 14))
	save_mat("asphalt_worn", alb, h, r, 5.0, 1.2, 0.6, 80)


def grid_ids(n, size, rows, widths_seed, per_row, stagger=0.5, jitter=0.0, warp=None):
	"""Coursed blocks. Returns row, col, distance to the edge (m), and local coordinates."""
	d = size / n
	y, x = np.mgrid[0:n, 0:n].astype(F) * d
	if warp is not None:
		x, y = x + warp[0], y + warp[1]
	rh = size / rows
	row = np.floor(y / rh).astype(np.int32) % rows
	fy = (y / rh) % 1
	r = rng(widths_seed)
	c = np.zeros((n, n), np.int32)
	dx = np.zeros((n, n), F)
	fx = np.zeros((n, n), F)
	bw = size / per_row
	for k in range(rows):
		e = (np.arange(per_row) + r.uniform(-jitter, jitter, per_row)) * bw + (k * stagger % 1) * bw
		m = row == k
		xx = (x[m] - e[0]) % size
		b = np.append((e - e[0]), size)
		i = np.clip(np.searchsorted(b, xx, "right") - 1, 0, per_row - 1)
		c[m] = i
		dx[m] = np.minimum(xx - b[i], b[i + 1] - xx)
		fx[m] = (xx - b[i]) / (b[i + 1] - b[i])
	dy = np.minimum(fy, 1 - fy) * rh
	return row, c, np.minimum(dx, dy), fx, fy


def g_paving():
	n, s, size = 1024, "pave", 3.0
	w = noise(n, n, 6, 80, 1.2, s + "w") * 0.0014
	row, c, e, fx, fy = grid_ids(n, size, 5, s, 4, 0.5, 0.0, (w, w))
	R = rng(s + "r").random((5, 4, 6)).astype(F)[row, c]
	fine, mid, big = noise(n, n, 120, 512, 0.2, s + "f"), noise(n, n, 10, 120, 1.0, s + "m"), noise(n, n, 1, 9, 1.2, s + "b")
	t = 0.50 + 0.10 * (R[..., 0] - 0.5) + 0.022 * mid + 0.028 * fine + 0.022 * big
	alb = np.dstack([t * (1.0 + 0.05 * (R[..., 1] - 0.3)), t * 0.985, t * (0.945 - 0.05 * R[..., 1])])
	slab = sst(0.003, 0.010, e)
	joint = 1 - slab
	moss = sst(-0.2, 1.4, noise(n, n, 2, 40, 1.0, s + "moss"))
	alb = mix(alb, col(62, 58, 50), joint * 0.95)
	near = sst(0.05, 0.0, e + 0.012 * mid)
	alb = mix(alb, col(70, 84, 44), near * moss * 0.65)
	alb = alb * (1 - 0.18 * near)[..., None]
	st = sst(0.8, 2.4, noise(n, n, 2, 20, 1.5, s + "st"))
	alb = alb * (1 - 0.3 * st)[..., None]
	gum = spots(n, 90, 3, 6.5, s + "gum", 1.3)
	alb = mix(alb, col(92, 92, 90), gum * 0.55)
	gum2 = spots(n, 30, 3, 6, s + "gum2", 1.3)
	alb = mix(alb, col(188, 184, 176), gum2 * 0.5)
	cr = cracks(n, 5, s + "cr", 0.022, 0.8) * (R[..., 2] > 0.72) * slab
	alb = alb * (1 - 0.6 * cr)[..., None]
	tilt = ((fx - 0.5) * (R[..., 3] - 0.5) + (fy - 0.5) * (R[..., 4] - 0.5)) * 0.014
	h = slab * (0.006 + 0.003 * R[..., 5] + tilt) + 0.0004 * mid + 0.0004 * fine - 0.004 * cr + 0.001 * gum
	alb, h = litter(alb, h, n, 14, s + "lf", (12, 24))
	save_mat("paving", alb, h, 0.74 + 0.03 * mid - 0.1 * st + 0.1 * joint, size, 1.0, 0.7)


def g_setts():
	n, s, size = 1024, "sett", 2.4
	w = (noise(n, n, 5, 60, 1.3, s + "w") * 0.004, noise(n, n, 5, 60, 1.3, s + "w2") * 0.004)
	row, c, e, fx, fy = grid_ids(n, size, 20, s, 13, 0.47, 0.14, w)
	R = rng(s + "r").random((20, 13, 5)).astype(F)[row, c]
	fine, mid = noise(n, n, 100, 512, 0.2, s + "f"), noise(n, n, 12, 100, 1.0, s + "m")
	pal = np.array([(112, 112, 116), (92, 94, 101), (128, 122, 114), (104, 92, 88), (78, 81, 88), (120, 108, 98)], F) / 255
	alb = pal[(R[..., 0] * 5.99).astype(int)] * (0.86 + 0.3 * R[..., 1:2])
	alb = alb * (1 + 0.07 * mid + 0.09 * fine)[..., None]
	dome = sst(0.002, 0.034, e) ** 0.7
	jt = sst(0.011, 0.004, e + 0.002 * mid)
	moss = sst(0.0, 1.5, noise(n, n, 2, 30, 1.0, s + "moss"))
	alb = mix(alb, col(48, 44, 38), jt)
	alb = mix(alb, col(66, 82, 40), sst(0.02, 0.004, e) * moss * 0.7)
	alb = alb * (0.72 + 0.28 * dome)[..., None]
	h = dome * (0.014 + 0.006 * R[..., 2]) + 0.0008 * mid + 0.0003 * fine + ((fx - .5) * (R[..., 3] - .5)) * 0.01 * dome
	alb, h = litter(alb, h, n, 9, s + "lf", (14, 26))
	save_mat("setts", alb, h, 0.62 + 0.25 * jt - 0.1 * dome + 0.03 * mid, size, 1.0, 0.75)


def g_concrete():
	n, s = 1024, "conc"
	fine, mid, big = noise(n, n, 100, 512, 0.3, s + "f"), noise(n, n, 8, 100, 1.2, s + "m"), noise(n, n, 1, 8, 1.2, s + "b")
	t = 0.52 + 0.035 * big + 0.03 * mid + 0.015 * fine
	alb = np.dstack([t, t * 0.985, t * 0.95])
	pores = spots(n, 700, 1, 2.6, s + "p", 1.0)
	cr = cracks(n, 3, s + "cr", 0.012, 0.55)
	st = sst(0.5, 2.2, noise(n, n, 2, 30, 1.5, s + "st"))
	alb = alb * (1 - 0.35 * pores - 0.5 * cr)[..., None]
	alb = alb * (1 - 0.32 * st)[..., None]
	alb = mix(alb, col(136, 96, 62), sst(1.6, 2.6, noise(n, n, 3, 40, 1.3, s + "rust")) * 0.35)
	h = 0.0009 * mid + 0.0003 * fine - 0.0025 * pores - 0.004 * cr
	save_mat("concrete", alb, h, 0.8 + 0.03 * mid - 0.1 * st, 3.0, 1.2, 0.5, 78)


def strokes(n, count, seed, ln, pal, wd=2, ss=1, lean=6.3, dark=0.45):
	"""Dense layered grass or straw strokes, dark first and light on top. Returns RGB and height."""
	r = rng(seed)
	X, A, L = r.random((count, 2)) * n, r.random(count) * lean, r.uniform(ln[0], ln[1], count)
	P, K = r.integers(0, len(pal), count), r.uniform(0.75, 1.2, count)
	hm = Image.new("L", (n + n // 4, n + n // 4), 0)
	hd = ImageDraw.Draw(hm)

	def dr(d, N, m):
		for i in range(count):
			t = i / count
			c = pal[P[i]] * (dark + (1 - dark) * t) * K[i]
			x, y = X[i] * N / n + m, X[i][1] * N / n + m
			x = X[i][0] * N / n + m
			a, l = A[i], L[i] * N / n
			b = a + 0.5 * math.sin(i * 1.7)
			p = [(x, y), (x + l * .5 * math.cos(a), y + l * .5 * math.sin(a)), (x + l * (.5 * math.cos(a) + .5 * math.cos(b)), y + l * (.5 * math.sin(a) + .5 * math.sin(b)))]
			d.line(p, fill=(int(c[0]), int(c[1]), int(c[2]), 255), width=wd * ss)
			hd.line([(u / ss, v / ss) for u, v in p], fill=int(60 + 195 * t), width=wd)
	a, m = wrapped(n, ss, dr)
	o = fold(a, m)
	hh = np.asarray(hm, F) / 255
	hf = fold(np.dstack([hh, hh, hh, (hh > 0).astype(F)]), m)[..., 0]
	return o, hf


def g_grass():
	n, s = 1024, "grass"
	pal = np.array([(76, 120, 48), (62, 104, 42), (96, 138, 58), (52, 92, 42), (122, 146, 74), (84, 112, 50), (150, 150, 96)], F)
	o, hf = strokes(n, 46000, s, (14, 34), pal, 2, dark=0.34)
	base = np.ones((n, n, 3), F) * col(48, 50, 26)
	alb = mix(base, o[..., :3], o[..., 3])
	big, mid = noise(n, n, 1, 7, 1.1, s + "b"), noise(n, n, 6, 40, 1.0, s + "m")
	alb = alb * (1 + 0.07 * big + 0.07 * mid)[..., None]
	alb = mix(alb, alb * col(290, 262, 200), sst(0.8, 2.2, noise(n, n, 2, 14, 1.2, s + "dry")) * 0.6)
	h = hf * 0.02 + 0.006 * mid
	for k in range(2):      # clover and daisies
		cl = spots(n, 160, 3, 6, s + "cl%d" % k, 1.5) * sst(0.4, 1.2, noise(n, n, 2, 8, 1, s + "cm"))
		alb = mix(alb, col(74, 122, 52) if k == 0 else col(88, 134, 64), cl * 0.8)
	alb = mix(alb, col(225, 225, 210), spots(n, 34, 1.6, 2.6, s + "daisy", 1.0) * 0.9)
	alb, h = litter(alb, h, n, 34, s + "lf", (13, 24))
	save_mat("grass", alb, h, 0.88 + 0 * h, 2.5, 0.8, 0.45, 76, qn=78)


def pebbles(n, cells, seed, thr=0.0):
	f1, f2, id_ = worley(n, cells, cells, seed, 0.95, (noise(n, n, 10, 90, 1, seed + "a") * 0.07, noise(n, n, 10, 90, 1, seed + "b") * 0.07))
	m = sst(0.06, 0.30, f2 - f1) * (id_[..., 0] > thr)
	return m, id_


def g_dirt():
	n, s = 1024, "dirt"
	fine, mid, big = noise(n, n, 90, 512, 0.4, s + "f"), noise(n, n, 6, 90, 1.2, s + "m"), noise(n, n, 1, 6, 1.0, s + "b")
	alb = mix(np.ones((n, n, 3), F) * col(112, 98, 74), col(66, 56, 42), np.clip(0.5 + 0.34 * mid + 0.2 * big, 0, 1))
	alb = alb * (1 + 0.11 * fine)[..., None]
	p, id_ = pebbles(n, 70, s + "p", 0.86)
	alb = mix(alb, np.dstack([0.36 + 0.14 * id_[..., 1]] * 3) * col(262, 240, 208), p * 0.75)
	o, hf = strokes(n, 1500, s + "st", (12, 30), np.array([(140, 122, 76), (86, 98, 48), (110, 92, 58)], F), 2)
	alb = mix(alb, o[..., :3], o[..., 3] * 0.8)
	h = 0.007 * mid + 0.0012 * fine + 0.008 * p + 0.004 * o[..., 3]
	alb, h = litter(alb, h, n, 60, s + "lf", (12, 24))
	save_mat("dirt", alb, h, 0.9 - 0.1 * p, 2.5, 1.0, 0.6, 78)


def g_sand():
	n, s = 1024, "sand"
	fine, mid, big = noise(n, n, 120, 512, 0, s + "f"), noise(n, n, 8, 90, 1.4, s + "m"), noise(n, n, 1, 6, 1.0, s + "b")
	y, x = np.mgrid[0:n, 0:n].astype(F) / n
	rp = np.sin(2 * math.pi * (17 * y + 2 * x) + 1.5 * noise(n, n, 1, 6, 1.0, s + "rw"))
	alb = np.ones((n, n, 3), F) * col(186, 160, 116) * (1 + 0.05 * rp + 0.05 * big + 0.05 * mid + 0.07 * fine)[..., None]
	h = 0.007 * (0.5 + 0.5 * rp) ** 1.4 * (0.75 + 0.25 * np.clip(big, -1, 1)) + 0.004 * mid + 0.0005 * fine
	for i, c in enumerate(((222, 210, 190), (92, 78, 62), (60, 66, 40))):
		m = spots(n, (90, 120, 30)[i], 1.5, 5, s + "sh%d" % i, 1.0)
		alb = mix(alb, col(*c), m * 0.8)
		h = h + 0.003 * m
	save_mat("sand", alb, h, 0.9 + 0 * h, 2.5, 1.0, 0.5, 78)


def g_gravel():
	n, s = 1024, "grav"
	fine, mid = noise(n, n, 100, 512, 0.2, s + "f"), noise(n, n, 6, 60, 1.0, s + "m")
	alb = np.ones((n, n, 3), F) * col(58, 52, 46)
	h = 0 * fine
	pal = np.array([(150, 140, 126), (122, 116, 110), (170, 156, 134), (104, 96, 92), (136, 118, 98), (94, 98, 104)], F) / 255
	for k, (cells, thr, amp) in enumerate(((74, 0.0, 0.008), (46, 0.45, 0.014))):
		p, id_ = pebbles(n, cells, s + "p%d" % k, thr)
		c = pal[(id_[..., 1] * 5.99).astype(int)] * (0.72 + 0.45 * id_[..., 2:3])
		alb = mix(alb, c * (0.55 + 0.45 * p)[..., None], sst(0.02, 0.35, p))
		h = np.maximum(h, amp * p * (0.6 + 0.4 * id_[..., 0]))
	alb = alb * (1 + 0.08 * fine + 0.07 * mid)[..., None]
	save_mat("gravel", alb, h, 0.84 + 0 * h, 2.0, 0.9, 0.75, 76, qn=80)


def g_rock():
	n, s = 1024, "rock"
	fine, mid, big = noise(n, n, 60, 512, 0.7, s + "f"), noise(n, n, 5, 60, 1.2, s + "m"), noise(n, n, 1, 6, 1.0, s + "b")
	w = [noise(n, n, 2, 90, 1.7, s + k) * 0.16 for k in ("wx", "wy")]
	f1, f2, id_ = worley(n, 5, 9, s + "w", 1.0, w)
	g1, g2, id2 = worley(n, 16, 26, s + "w2", 1.0, (w[0] * 1.5, w[1] * 1.5))
	h = 0.10 * id_[..., 0] + 0.05 * sst(0, 0.2, f2 - f1) + 0.025 * id2[..., 0] + 0.012 * sst(0, 0.2, g2 - g1) + 0.012 * mid + 0.0025 * fine
	t = 0.40 + 0.09 * (id_[..., 1] - 0.5) + 0.06 * (id2[..., 1] - 0.5) + 0.03 * mid + 0.03 * fine
	alb = np.dstack([t * 1.03, t * 0.98, t * 0.90])
	alb = alb * (1 - 0.5 * sst(0.09, 0.0, f2 - f1) - 0.22 * sst(0.1, 0, g2 - g1))[..., None]
	alb = mix(alb, col(78, 86, 46), sst(0.5, 1.7, noise(n, n, 2, 60, 1.0, s + "mo")) * 0.6)
	alb = mix(alb, col(170, 168, 150), sst(1.5, 2.2, noise(n, n, 6, 90, 0.9, s + "li")) * 0.5)
	save_mat("rock", alb, h, 0.82 + 0.03 * mid, 4.0, 0.8, 0.7, 78)


# ------------------------------------------------------------------ wall canvas (metres)


class Wall:
	"""Height, albedo, roughness and alpha of a piece of wall. x to the right, y up, in metres. Everything wraps."""

	def __init__(s, w, h, W, H, seed):
		s.w, s.h_m, s.W, s.H, s.seed = w, h, W, H, seed
		s.dx, s.dy = w / W, h / H
		s.x = ((np.arange(W) + 0.5) * s.dx).astype(F)[None, :]
		s.y = (h - (np.arange(H) + 0.5) * s.dy).astype(F)[:, None]
		s.a = np.ones((H, W, 3), F) * 0.5
		s.h = np.zeros((H, W), F)
		s.r = np.full((H, W), 0.85, F)
		s.m = np.zeros((H, W), F)

	def n(s, f0, f1, beta, tag, ax=1.0, ay=1.0):
		return noise(s.H, s.W, f0, f1, beta, s.seed + tag, ax, ay)

	def _spans(s, x0, y0, x1, y1, pad=0.0):
		for oy in (-s.h_m, 0, s.h_m):
			for ox in (-s.w, 0, s.w):
				a, b, c, d = x0 + ox, y0 + oy, x1 + ox, y1 + oy
				i0, i1 = int(math.floor((a - pad) / s.dx)), int(math.ceil((c + pad) / s.dx)) + 1
				j0, j1 = int(math.floor((s.h_m - d - pad) / s.dy)), int(math.ceil((s.h_m - b + pad) / s.dy)) + 1
				i0, i1, j0, j1 = max(i0, 0), min(i1, s.W), max(j0, 0), min(j1, s.H)
				if i0 < i1 and j0 < j1:
					yield (slice(j0, j1), slice(i0, i1)), a, b, c, d

	def put(s, x0, y0, x1, y1, c=None, h=None, add=None, r=None, m=None, k=1.0, soft=0.0, bevel=0.0, mul=None):
		"""Rectangle. c colour, h absolute height, add relative height, r roughness, m alpha, k opacity, soft edge in m."""
		for q, a, b, cc, d in s._spans(x0, y0, x1, y1, soft):
			x, y = s.x[:, q[1]], s.y[q[0], :]
			ex, ey = max(soft, s.dx), max(soft, s.dy)
			g = np.clip(np.minimum(x - a, cc - x) / ex + 0.5, 0, 1) * np.clip(np.minimum(y - b, d - y) / ey + 0.5, 0, 1) * k
			s._apply(q, g, c, h, add, r, m, mul, np.minimum(np.minimum(x - a, cc - x), np.minimum(y - b, d - y)) if bevel else None, bevel)

	def shape(s, g, c=None, h=None, add=None, r=None, m=None, mul=None):
		s._apply((slice(None), slice(None)), g, c, h, add, r, m, mul, None, 0)

	def _apply(s, q, g, c, h, add, r, m, mul, e, bevel):
		if c is not None:
			s.a[q] = mix(s.a[q], c if isinstance(c, np.ndarray) else col(*c), g)
		if mul is not None:
			s.a[q] = s.a[q] * (1 + (mul - 1) * g)[..., None]
		if h is not None:
			t = h if e is None else h - bevel * (1 - np.clip(e / bevel, 0, 1))
			s.h[q] += (t - s.h[q]) * g
		if add is not None:
			s.h[q] += (add if e is None else add * np.clip(e / bevel, 0, 1)) * g
		if r is not None:
			s.r[q] += (r - s.r[q]) * g
		if m is not None:
			s.m[q] += (m - s.m[q]) * g

	# -- base surfaces
	def brick(s, courses, per_row, pal, mortar, bond="flemish", relief=0.007, dark_hdr=0.0, spall=0.5):
		sd = s.seed + "bk"
		x = s.x + s.n(6, 90, 1.1, "bw") * 0.0016
		y = s.y + s.n(6, 90, 1.1, "bv") * 0.0013
		ch, pitch = s.h_m / courses, s.w / per_row
		row = np.floor(y / ch).astype(np.int32)
		fy = y / ch - row
		u = x / pitch + 0.5 * (row & 1)
		k = np.floor(u).astype(np.int32)
		f = u - k
		if bond == "flemish":
			hd = f > 2 / 3
			fx = np.where(hd, (f - 2 / 3) * 3, f * 1.5)
			bw = np.where(hd, pitch / 3, pitch * 2 / 3)
			c = (k % per_row) * 2 + hd
		else:
			hd = np.zeros_like(f, bool)
			fx, bw, c = f, pitch, k % per_row
		row = row % courses
		R = rng(sd).random((courses, per_row * 2, 6)).astype(F)[row, c]
		dx, dy = np.minimum(fx, 1 - fx) * bw, np.minimum(fy, 1 - fy) * ch
		e = np.minimum(dx, dy) - np.clip(0.012 - np.hypot(dx, dy) * 0.6, 0, 0.004)
		br = sst(0.0030, 0.0075, e)
		pal = np.array(pal, F) / 255
		a = pal[np.minimum((R[..., 0] * len(pal)).astype(int), len(pal) - 1)] * (0.80 + 0.38 * R[..., 1:2])
		if dark_hdr:
			a = mix(a, a * 0.5, (hd & (R[..., 2] < dark_hdr)).astype(F))
		fine, mid, big = s.n(90, 512, 0.3, "f"), s.n(10, 90, 1.0, "m"), s.n(1, 8, 1.1, "b")
		a = a * (1 + 0.07 * fine + 0.06 * mid)[..., None]
		grad = (fy - 0.5) * (R[..., 3] - 0.3) * 0.18 + (fx - 0.5) * (R[..., 4] - 0.5) * 0.22   # kiln marks
		a = a * (1 + grad)[..., None]
		chip = sst(1.35, 1.9, s.n(14, 70, 0.8, "chip")) * spall
		a = mix(a, a * 1.28 + 0.03, chip)
		mo = col(*mortar) * (1 + 0.08 * fine + 0.10 * mid)[..., None]
		s.a = mix(mo, a, br)
		s.a = s.a * (1 + 0.05 * big)[..., None]
		s.h = br * (relief + 0.0025 * R[..., 5]) + 0.0006 * fine * br + 0.0005 * mid - chip * br * 0.003
		s.r = 0.88 - 0.05 * br + 0.02 * mid
		soot = sst(0.2, 2.0, s.n(1, 16, 1.4, "soot"))
		s.a = s.a * (1 - 0.24 * soot)[..., None]
		eff = sst(1.2, 2.3, s.n(2, 30, 1.2, "eff"))      # white salt bloom
		s.a = mix(s.a, col(196, 188, 176), eff * 0.22)

	def ashlar(s, rows, per_row, base, joint=0.012, vary=0.10, v=True, jitter=0.0):
		ch, bw = s.h_m / rows, s.w / per_row
		row = np.floor(s.y / ch).astype(np.int32)
		u = s.x / bw + 0.5 * (row & 1)
		k = np.floor(u).astype(np.int32)
		dx = np.minimum(u - k, 1 - u + k) * bw
		fy = s.y / ch - row
		dy = np.minimum(fy, 1 - fy) * ch
		R = rng(s.seed + "as").random((rows, per_row, 3)).astype(F)[row % rows, k % per_row]
		fine, mid = s.n(80, 512, 0.3, "f"), s.n(6, 80, 1.1, "m")
		s.a = col(*base) * (1 + vary * (R[..., 0:1] * 2 - 1) + 0.03 * (R[..., 1:2] - 0.5) * np.array([1, 0, -1], F))
		s.a = s.a * (1 + 0.035 * fine + 0.045 * mid)[..., None]
		e = np.minimum(dx, dy)
		g = sst(joint * 0.2, joint * (1.6 if v else 0.6), e)
		s.a = s.a * (0.62 + 0.38 * g)[..., None]
		s.h = g * joint * 0.8 + 0.0007 * mid + 0.0003 * fine
		s.r = 0.8 + 0.03 * mid

	def stucco(s, base, grain=0.0006, vary=0.04):
		fine, mid, big = s.n(90, 512, 0.4, "f"), s.n(8, 90, 1.1, "m"), s.n(1, 8, 1.1, "b")
		s.a = col(*base) * (1 + 0.02 * fine + vary * 0.6 * mid + vary * big)[..., None]
		s.h = grain * fine + 0.0009 * mid
		s.r = 0.78 + 0.03 * mid

	def boards(s, pitch_n, base, vertical=True):
		"""Board-marked concrete."""
		p = (s.x / s.w if vertical else s.y / s.h_m) * pitch_n
		k = np.floor(p).astype(np.int32) % pitch_n
		f = p - np.floor(p)
		R = rng(s.seed + "bo").random((pitch_n, 2)).astype(F)[k]
		grain = s.n(4, 400, 0.7, "gr", 1.0, 0.06) if vertical else s.n(4, 400, 0.7, "gr", 0.06, 1.0)
		fine, mid, big = s.n(90, 512, 0.3, "f"), s.n(8, 90, 1.1, "m"), s.n(1, 8, 1.1, "b")
		s.a = np.ones((s.H, s.W, 3), F) * col(*base) * (0.93 + 0.14 * R[..., 0:1])
		s.a = s.a * (1 + 0.035 * grain + 0.02 * fine + 0.05 * mid + 0.05 * big)[..., None]
		edge = sst(0.06, 0.0, np.minimum(f, 1 - f))
		s.a = s.a * (1 - 0.18 * edge)[..., None]
		s.h = 0.004 * R[..., 1] + 0.0009 * grain - 0.002 * edge + 0.0006 * mid
		s.r = 0.84 + 0.03 * mid

	# -- weather
	def dirt(s, amt=0.25, c=(40, 36, 32)):
		"""General rain streaks and blotches."""
		st = s.n(3, 130, 0.75, "stk", 1.0, 0.035)
		g = sst(0.1, 2.4, st + 0.6 * s.n(1, 6, 1.0, "stb")) * amt
		s.a = mix(s.a, col(*c), g)

	def drip(s, x0, x1, y, ln, amt=0.45, c=(34, 31, 28)):
		"""Dark streaks that run down from a ledge."""
		st = s.n(5, 160, 0.5, "dr", 1.0, 0.03)
		t = (y - s.y) % s.h_m
		g = np.exp(-t / ln * 2.0) * (t < ln * 2.2) * sst(-0.7, 1.4, st)
		g = g * np.clip((s.x - x0) / 0.05 + 0.5, 0, 1) * np.clip((x1 - s.x) / 0.05 + 0.5, 0, 1)
		s.a = mix(s.a, col(*c), g * amt)

	def moss(s, amt, tag="mo"):
		s.a = mix(s.a, col(74, 82, 42), sst(0.8, 2.2, s.n(2, 60, 1.0, tag)) * amt)

	# -- parts
	def ledge(s, x0, y0, x1, y1, out, c=(176, 168, 152), r=0.75, m=0.1, drip=0.5):
		if drip:
			s.drip(x0, x1, y0, 0.45, drip)
		s.put(x0, y0, x1, y1, c, out, r=r, m=m, bevel=min(0.02, (y1 - y0) * 0.3))

	def glass(s, x0, y0, x1, y1, h=-0.09):
		s.put(x0, y0, x1, y1, (26, 30, 36), h, r=0.05, m=1.0)

	def window(s, x0, y0, x1, y1, xs, ys, fw=0.05, bar=0.025, c=(222, 218, 208), depth=0.09, wood=True):
		"""Recess, outer frame, glass and glazing bars at the given x and y (absolute metres)."""
		s.put(x0, y0, x1, y1, (120, 112, 100), -depth, r=0.8, m=0.1)
		s.put(x0 + 0.01, y0 + 0.01, x1 - 0.01, y1 - 0.01, c, -depth + 0.03, r=0.5, m=0.1, bevel=0.012)
		s.glass(x0 + fw, y0 + fw, x1 - fw, y1 - fw, -depth - 0.01)
		for x in xs:
			s.put(x - bar / 2, y0 + fw * 0.8, x + bar / 2, y1 - fw * 0.8, c, -depth + 0.018, r=0.5, m=0.1, bevel=0.008)
		for y in ys:
			s.put(x0 + fw * 0.8, y - bar / 2, x1 - fw * 0.8, y + bar / 2, c, -depth + 0.018, r=0.5, m=0.1, bevel=0.008)

	def sash(s, x0, y0, x1, y1, nx, ny, c=(226, 222, 212)):
		"""Vertical sliding sash with nx * ny panes per sash."""
		my, fw = (y0 + y1) / 2, 0.06
		w = x1 - x0 - 2 * fw
		s.window(x0, y0, x1, y1, [x0 + fw + w * k / nx for k in range(1, nx)], [], fw, 0.024, c, 0.10)
		for a, b in ((y0 + fw, my), (my, y1 - fw)):
			for k in range(1, ny):
				yy = a + (b - a) * k / ny
				s.put(x0 + fw, yy - 0.012, x1 - fw, yy + 0.012, c, -0.08, r=0.5, m=0.1, bevel=0.008)
		s.put(x0 + 0.03, my - 0.03, x1 - 0.03, my + 0.03, c, -0.06, r=0.5, m=0.1, bevel=0.01)
		s.put(x0 + 0.03, y0 + 0.01, x1 - 0.03, y0 + 0.11, c, -0.075, r=0.5, m=0.1, bevel=0.01)

	def out(s, strength=1.0, ao=0.6, top=0.4):
		"""Finish: baked shade, normals. Returns albedo+alpha and normal+roughness images as arrays."""
		h = s.h + (s.m > 0.5) * s.n(2, 14, 1.4, "gl") * 0.0009      # old glass is not flat
		k = shade(np.ones((s.H, s.W, 1), F), s.h, s.dx, s.dy, ao, top)[..., 0]
		a = s.a * np.where(s.m > 0.5, 0.5 + 0.5 * k, k)[..., None]
		nx, ny = normal(np.clip(h, -0.4, 0.4), s.dx, s.dy, strength)
		return u8(np.dstack([a, s.m])), u8(np.dstack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, s.r]))


# ------------------------------------------------------------------ wall materials (UV in metres)


def save_wall(name, c, strength=1.0, ao=0.6, top=0.15, q=75):
	src = [os.path.join(SRC, "%s_%s.jpg" % (name, k)) for k in ("diff", "nor_gl", "arm")]
	if all(os.path.exists(p) for p in src):
		save_mat(name, c.a, c.h, c.r, c.w)
		return
	a, n = c.out(strength, ao, top)
	write(Image.fromarray(a[..., :3], "RGB"), name + "_a.webp", q)      # walls need no height
	write(Image.fromarray(n, "RGB"), name + "_n.jpg", 76)


RED = [(158, 78, 56), (142, 66, 48), (170, 90, 62), (128, 58, 46), (150, 84, 66), (176, 102, 72), (112, 54, 46)]
YEL = [(186, 156, 108), (172, 142, 98), (196, 170, 124), (158, 128, 90), (178, 150, 114), (142, 118, 88)]
DRK = [(96, 66, 56), (82, 58, 52), (112, 74, 60), (72, 54, 52), (104, 80, 68), (88, 70, 66)]
BUF = [(190, 160, 122), (180, 148, 112), (200, 174, 138), (166, 136, 106), (184, 166, 138)]


def w_brick_red():
	c = Wall(2.7, 2.7, 1024, 1024, "bred")
	c.brick(36, 8, RED, (166, 154, 136), dark_hdr=0.35)
	c.dirt(0.28)
	c.moss(0.25)
	save_wall("brick_red", c)


def w_brick_yellow():
	c = Wall(2.7, 2.7, 1024, 1024, "byel")
	c.brick(36, 8, YEL, (158, 148, 130), dark_hdr=0.2)
	c.dirt(0.42)
	save_wall("brick_yellow", c)


def w_brick_dark():
	c = Wall(2.7, 2.7, 1024, 1024, "bdrk")
	c.brick(36, 12, DRK, (122, 114, 104), "stretcher", dark_hdr=0.0)
	c.dirt(0.35)
	c.moss(0.3)
	save_wall("brick_dark", c)


def w_stone():
	n, s = 1024, "stone"
	c = Wall(2.4, 2.4, n, n, s)
	w = (c.n(3, 40, 1.3, "w1") * 0.007, c.n(3, 40, 1.3, "w2") * 0.007)
	row, cc, e, fx, fy = grid_ids(n, 2.4, 10, s, 6, 0.43, 0.24, w)
	R = rng(s + "r").random((10, 6, 4)).astype(F)[row, cc]
	fine, mid = c.n(80, 512, 0.4, "f"), c.n(5, 80, 1.1, "m")
	pal = np.array([(172, 156, 128), (156, 140, 114), (184, 172, 146), (140, 126, 108), (164, 142, 108)], F) / 255
	c.a = pal[(R[..., 0] * 4.99).astype(int)] * (0.84 + 0.3 * R[..., 1:2]) * (1 + 0.05 * fine + 0.08 * mid)[..., None]
	st = sst(0.006, 0.022, e)
	c.a = mix(col(128, 118, 100) * (1 + 0.1 * mid)[..., None], c.a, st)
	c.h = st * (0.018 + 0.012 * R[..., 2]) + 0.0045 * mid * st + 0.0009 * fine
	c.r = 0.86 + 0.02 * mid
	c.dirt(0.35)
	c.moss(0.4)
	save_wall("stone", c)


def w_render():
	c = Wall(3.0, 3.0, 1024, 1024, "rend")
	c.stucco((206, 200, 188), 0.0011, 0.05)
	cr = cracks(1024, 3, "rendcr", 0.010, 0.6)
	c.shape(cr, h=None, add=-0.002, mul=0.55)
	fl = sst(1.75, 1.95, c.n(2, 40, 0.9, "flake"))
	c.shape(fl, (150, 138, 120), add=-0.0025, r=0.92)
	c.shape(sst(0.35, 0.0, np.abs(c.n(2, 40, 0.9, "flake") - 1.72)) * 0.25, mul=0.8)
	c.dirt(0.40, (72, 66, 56))
	c.moss(0.15)
	save_wall("render", c, 1.3)


def w_concrete_wall():
	c = Wall(3.0, 3.0, 1024, 1024, "cwall")
	c.boards(20, (142, 139, 131))
	for x in (0.0, 1.5):
		c.put(x - 0.008, 0, x + 0.008, 3, mul=0.5, add=-0.008)
	for y in (0.0, 1.5):
		c.put(0, y - 0.008, 3, y + 0.008, mul=0.5, add=-0.008)
	for x in (0.35, 1.15, 1.85, 2.65):
		for y in (0.4, 1.1, 1.9, 2.6):
			g = sst(0.022, 0.014, np.hypot(c.x - x, c.y - y))
			c.shape(g, (74, 72, 68), add=-0.02)
			c.drip(x - 0.03, x + 0.03, y, 0.35, 0.35)
	c.dirt(0.5)
	c.shape(sst(1.6, 2.6, c.n(2, 40, 1.2, "ru", 1, 0.3)) * 0.5, (134, 84, 48))
	save_wall("concrete_wall", c, 1.2)


def w_corrugated():
	c = Wall(2.0, 2.0, 512, 512, "corr")
	ph = np.sin(c.x / 2.0 * 2 * math.pi * 16)
	mid, fine, st = c.n(4, 60, 1.1, "m"), c.n(50, 256, 0.2, "f"), c.n(3, 200, 0.6, "s", 1, 0.06)
	c.a = np.ones((512, 512, 3), F) * col(164, 168, 170) * (0.88 + 0.1 * ph + 0.03 * mid + 0.02 * fine + 0.03 * st)[..., None]
	c.h = 0.016 * ph + 0.0003 * mid + np.zeros((512, 512), F)
	c.r = 0.45 + 0.05 * mid
	for y in (0.02, 1.02):
		c.put(0, y - 0.012, 2, y + 0.012, mul=0.62, add=-0.003)
	ru = sst(0.9, 1.9, c.n(2, 70, 1.0, "ru", 1, 0.35) + 0.4 * sst(0.35, 0.0, (c.y - 0.02) % 1.0))
	c.shape(ru, np.ones((512, 512, 3), F) * col(122, 66, 36) * (1 + 0.16 * fine + 0.15 * mid)[..., None], r=0.9)
	for x in np.arange(0.03, 2, 0.25):
		for y in (0.06, 1.06):
			g = sst(0.012, 0.006, np.hypot(c.x - x, c.y - y))
			c.shape(g, (92, 90, 86), add=0.004)
			c.drip(x - 0.012, x + 0.012, y, 0.25, 0.8, (108, 58, 32))
	c.dirt(0.35)
	save_wall("corrugated", c, 1.0, 0.4, 0.0, 85)


def w_wood():
	c = Wall(2.0, 2.0, 512, 512, "wood")
	p = c.x / 2.0 * 16
	k = np.floor(p).astype(int) % 16
	f = p - np.floor(p)
	R = rng("woodr").random((16, 3)).astype(F)[k]
	gr = np.sin((c.n(2, 200, 0.9, "g", 1.0, 0.07) * 2.2 + f * 5 + R[..., 0] * 9) * 3.0)
	mid = c.n(3, 60, 1.0, "m")
	c.a = np.ones((512, 512, 3), F) * col(142, 104, 70) * (0.72 + 0.5 * R[..., 1:2]) * (1 + 0.11 * gr + 0.05 * mid)[..., None]
	gap = sst(0.05, 0.02, np.minimum(f, 1 - f))
	c.a = c.a * (1 - 0.85 * gap)[..., None]
	c.h = 0.004 * R[..., 2] + 0.0008 * gr - 0.012 * gap + np.zeros((512, 512), F)
	c.r = 0.78 + 0.05 * gr
	kn = spots(512, 16, 3, 6, "woodk", 2)
	c.shape(kn, (62, 38, 24), add=-0.001)
	for y in (0.3, 1.7):
		c.shape(sst(0.10, 0.05, np.abs(f - 0.5)) * sst(0.012, 0.007, np.abs(c.y - y)), (58, 54, 52), add=0.002)
	c.dirt(0.4, (58, 60, 48))
	c.moss(0.35)
	save_wall("wood", c, 1.0, 0.6, 0.0, 88)


def tiles(name, rows, per_row, base, vary, wave, thick, moss, size=3.0):
	c = Wall(size, size, 1024, 1024, name)
	ch, bw = size / rows, size / per_row
	y = c.y + c.n(4, 60, 1.0, "w") * 0.0015
	row = np.floor(y / ch).astype(np.int32)
	fy = y / ch - row
	u = c.x / bw + 0.5 * (row & 1) * (0 if wave else 1)
	k = np.floor(u).astype(np.int32)
	fx = u - k
	R = rng(name + "r").random((rows, per_row, 5)).astype(F)[row % rows, k % per_row]
	fine, mid, big = c.n(80, 512, 0.3, "f"), c.n(6, 80, 1.1, "m"), c.n(1, 7, 1.0, "b")
	pal = np.array(base, F) / 255
	c.a = pal[(R[..., 0] * (len(pal) - 0.01)).astype(int)] * (1 - vary + 2 * vary * R[..., 1:2]) * (1 + 0.05 * fine + 0.06 * mid + 0.05 * big)[..., None]
	c.h = thick * (1 - fy) * (0.85 + 0.3 * R[..., 2])                  # the lower edge of each course is on top
	gap = sst(0.010, 0.003, np.minimum(fx, 1 - fx) * bw)
	if wave:
		prof = np.where(fx < 0.62, np.sin(fx / 0.62 * math.pi), -0.55 * np.sin((fx - 0.62) / 0.38 * math.pi))
		c.h = c.h + 0.028 * prof
		c.a = c.a * (0.86 + 0.16 * prof)[..., None]
		gap = gap * 0.3
	c.h = c.h + 0.0005 * fine + 0.001 * mid - 0.004 * gap
	c.a = c.a * (1 - 0.55 * gap)[..., None]
	c.a = c.a * (1 - 0.6 * sst(0.80, 0.99, fy))[..., None]             # shadow of the course above
	slip = (R[..., 3] < 0.03)
	c.a = np.where(slip[..., None], c.a * 0.55, c.a)
	c.r = 0.72 + 0.04 * mid
	c.shape(sst(0.6, 1.8, c.n(3, 90, 0.9, "mo")) * moss * (0.5 + 0.5 * sst(0.4, 0.0, fy)), (92, 98, 46), add=0.003, r=0.95)
	c.shape(sst(1.4, 2.0, c.n(8, 120, 0.8, "li")) * 0.5, (176, 170, 140))
	c.dirt(0.3)
	save_wall(name, c, 1.0, 0.6, 0.0)


def w_roof_tile():
	tiles("roof_tile", 9, 10, [(158, 84, 54), (142, 72, 48), (170, 98, 64), (124, 66, 50), (150, 92, 66)], 0.12, True, 0.022, 0.8)


def w_roof_slate():
	tiles("roof_slate", 15, 12, [(94, 100, 114), (80, 86, 98), (106, 106, 118), (88, 94, 100), (98, 90, 104)], 0.13, False, 0.010, 0.45)


def w_roof_flat():
	c = Wall(4.0, 4.0, 512, 512, "rflat")
	fine, mid, big = c.n(60, 256, 0.1, "f"), c.n(4, 60, 1.1, "m"), c.n(1, 5, 1.0, "b")
	c.a = np.ones((512, 512, 3), F) * col(92, 94, 96) * (1 + 0.10 * fine + 0.07 * mid + 0.08 * big)[..., None]
	c.h = 0.0015 * fine + 0.002 * mid
	c.r = 0.88 + 0.02 * mid
	for k in range(4):
		x = k + 0.02 * np.sin(c.y * math.pi / 2 + k)
		d = np.abs((c.x - x + 2) % 4 - 2)
		c.shape(sst(0.05, 0.03, d) * 0.6, (56, 57, 60), add=0.004, r=0.6)
	po = sst(0.4, 1.4, c.n(1, 10, 1.2, "po"))
	c.shape(po * 0.45, (54, 52, 48), r=0.55)
	c.shape(sst(0.25, 0.0, np.abs(c.n(1, 10, 1.2, "po") - 0.6)) * 0.3, (134, 130, 116))
	c.moss(0.4)
	save_wall("roof_flat", c, 1.0, 0.5, 0.0, 85)


def w_bark():
	c = Wall(1.0, 1.0, 512, 512, "bark")
	w = [c.n(2, 60, 1.3, k, 1, .4) * 0.20 for k in ("w1", "w2")]
	f1, f2, id_ = worley(512, 13, 4, "barkw", 1.0, w)
	fine, mid = c.n(20, 256, 0.6, "f", 1, 0.3), c.n(3, 40, 1.0, "m")
	pl = sst(0.02, 0.28, f2 - f1)
	c.a = mix(np.ones((512, 512, 3), F) * col(44, 34, 27), np.ones((512, 512, 3), F) * col(118, 98, 78) * (0.75 + 0.45 * id_[..., 0:1]), pl)
	c.a = c.a * (1 + 0.12 * fine + 0.05 * mid)[..., None]
	c.h = pl * 0.018 + 0.002 * fine
	c.r = 0.9 + 0 * fine
	c.moss(0.6)
	save_wall("bark", c, 0.9, 0.6, 0.0, 88)


def leaf_card(d, x, y, ang, ln, wd, c, k, lobes=0):
	"""Leaf with a light and a dark half and a midrib."""
	p = leaf_poly(x, y, ang, ln, wd, lobes)
	h = len(p) // 2
	d.polygon(p, fill=tuple(int(v * 0.80) for v in c) + (255,))
	d.polygon(p[:h] + [(x + ln * math.cos(ang), y + ln * math.sin(ang)), (x, y)], fill=tuple(int(min(v * 1.12, 255)) for v in c) + (255,))
	d.line([(x, y), (x + ln * 0.92 * math.cos(ang), y + ln * 0.92 * math.sin(ang))], fill=tuple(int(min(v * 1.35 + 12, 255)) for v in c) + (255,), width=max(1, int(k)))


def w_hedge():
	n, r = 1024, rng("hedge")
	pal = np.array([(62, 98, 40), (50, 84, 36), (78, 112, 46), (44, 72, 34), (94, 122, 54)], F)

	def dr(d, N, m):
		cnt = 15000
		for i in range(cnt):
			t = i / cnt
			x, y = r.random(2) * N * 1.2 + m - N * 0.1
			leaf_card(d, x, y, r.random() * 6.3, r.uniform(22, 38), r.uniform(12, 19), pal[r.integers(5)] * (0.25 + 0.85 * t ** 1.4) * r.uniform(0.8, 1.15), 1)
	o = fold(*wrapped(n, 1, dr))
	a = mix(np.ones((n, n, 3), F) * col(14, 20, 10), o[..., :3], o[..., 3])
	lum = a.mean(-1)
	h = blur(lum, 1.0) * 0.06 + 0.01 * noise(n, n, 2, 12, 1, "hg")
	a = a * (1 + 0.10 * noise(n, n, 2, 12, 1, "hg"))[..., None]
	im = Image.fromarray(u8(a)).resize((512, 512), Image.LANCZOS)
	save_mat("hedge", np.asarray(im, F) / 255, h[::2, ::2], np.full((512, 512), 0.7, F), 1.5, 0.8, 0.3, 86)


# ------------------------------------------------------------------ leaf cards (alpha = opacity, stem at the bottom centre)


def card(name, fn, n=512, ss=3):
	im = Image.new("RGBA", (n * ss, n * ss), (0, 0, 0, 0))
	fn(ImageDraw.Draw(im), n * ss)
	im = im.resize((n, n), Image.LANCZOS)
	a = np.asarray(im, F) / 255
	al = a[..., 3]
	# Bleed the colour into the transparent pixels, so that mipmaps have no dark rim.
	rgb = a[..., :3]
	b = np.dstack([blur(rgb[..., k] * al, 8) for k in range(3)]) / (blur(al, 8)[..., None] + 1e-3)
	rgb = np.where(al[..., None] > 0.6, rgb, np.clip(b, 0, 1))
	write(Image.fromarray(u8(np.dstack([rgb, al])), "RGBA"), name + "_a.webp", 88)


def c_leaves():
	r = rng("leaves")
	pal = np.array([(82, 122, 46), (66, 104, 40), (100, 138, 54), (54, 88, 36), (120, 142, 60)], F)

	def dr(d, N):
		tips = []

		def branch(x, y, a, l, w, depth):
			x1, y1 = x + l * math.cos(a), y + l * math.sin(a)
			d.line([(x, y), (x1, y1)], fill=(78, 62, 44, 255), width=max(2, int(w)))
			for t in np.linspace(0.25, 1.0, 6):
				tips.append((x + (x1 - x) * t, y + (y1 - y) * t, a))
			if depth:
				for k in range(4):
					t = r.uniform(0.35, 1.0)
					branch(x + (x1 - x) * t, y + (y1 - y) * t, a + r.choice([-1, 1]) * r.uniform(0.35, 1.0), l * r.uniform(0.45, 0.72), w * 0.6, depth - 1)
		for a0 in (-2.35, -1.85, -1.57, -1.25, -0.8):
			branch(N * 0.5, N * 0.99, a0 + r.uniform(-.08, .08), N * (0.60 if a0 != -1.57 else 0.66), N * 0.012, 2)
		L = []
		for x, y, a in tips:
			for _ in range(2):
				L.append((x, y, a + r.uniform(-1.3, 1.3)))
		r.shuffle(L)
		for i, (x, y, a) in enumerate(L):
			ln = N * r.uniform(0.045, 0.08)
			ex, ey = x + ln * math.cos(a), y + ln * math.sin(a)
			if not (N * .015 < ex < N * .985 and N * .015 < ey < N * .99 and N * .01 < x < N * .99 and N * .01 < y):
				continue
			leaf_card(d, x, y, a, ln, ln * r.uniform(0.5, 0.68), pal[r.integers(5)] * (0.5 + 0.6 * i / len(L)) * r.uniform(0.85, 1.12), N / 512 * 0.9)
	card("leaves", dr)


def c_pine():
	r = rng("pine")
	pal = np.array([(46, 78, 46), (38, 66, 42), (58, 92, 50), (68, 98, 58)], F)

	def dr(d, N):
		def twig(x, y, a, l, w):
			x1, y1 = x + l * math.cos(a), y + l * math.sin(a)
			d.line([(x, y), (x1, y1)], fill=(74, 54, 38, 255), width=max(2, int(w)))
			cnt = int(l / N * 330)
			for i in range(cnt):
				t = i / cnt
				s = 1 if i % 2 else -1
				b = a + s * r.uniform(0.5, 1.15)
				q = N * r.uniform(0.03, 0.06) * (1.1 - 0.5 * t)
				px, py = x + (x1 - x) * t, y + (y1 - y) * t
				c = pal[r.integers(4)] * r.uniform(0.7, 1.2)
				d.line([(px, py), (px + q * math.cos(b), py + q * math.sin(b))], fill=tuple(int(v) for v in c) + (255,), width=int(N / 512 * 2.2))
		twig(N * .5, N * .99, -math.pi / 2, N * .93, N * .014)
		for k in range(11):
			t = k / 11
			y = N * (0.93 - 0.82 * t)
			for s in (-1, 1):
				twig(N * .5, y + r.uniform(-1, 1) * N * .01, -math.pi / 2 + s * r.uniform(0.95, 1.2), N * (0.50 * (1 - t) ** 0.8 + 0.06), N * .007)
	card("pine", dr)


def c_palm():
	r = rng("palm")

	def dr(d, N):
		pts = [(N * (0.5 + 0.03 * math.sin(t * 3)), N * (0.99 - 0.80 * t)) for t in np.linspace(0, 1, 60)]
		for i in range(2, 60):
			t = i / 60
			x, y = pts[i]
			for s in (-1, 1):
				a = -math.pi / 2 + s * (1.15 - 0.75 * t) + r.uniform(-.06, .06)
				l = N * 0.47 * math.sin(math.pi * min(0.18 + 0.80 * t, 1)) ** 0.7 * r.uniform(0.86, 1.02)
				l = min(l, (N * 0.485) / max(abs(math.cos(a)), 0.2))
				c = np.array((84, 118, 48), F) * r.uniform(0.6, 1.15)
				b = a + s * 0.35
				p1 = (x + l * .55 * math.cos(a), y + l * .55 * math.sin(a))
				p2 = (p1[0] + l * .45 * math.cos(b), p1[1] + l * .45 * math.sin(b))
				w = N * 0.0085
				d.polygon([(x, y - w), p1[:1] + (p1[1] - w,), p2, p1[:1] + (p1[1] + w,), (x, y + w)], fill=tuple(int(v) for v in c) + (255,))
				d.line([(x, y), p1, p2], fill=tuple(int(min(v * 1.4, 255)) for v in c) + (255,), width=int(N / 512))
		d.line(pts, fill=(136, 134, 72, 255), width=int(N * 0.012))
	card("palm", dr)


def c_ivy():
	r = rng("ivy")
	pal = np.array([(56, 92, 42), (44, 76, 38), (72, 108, 50), (38, 62, 34)], F)

	def dr(d, N):
		L = []
		for k in range(9):
			x, y, a = N * (0.12 + 0.095 * k), N * 0.99, -math.pi / 2
			for i in range(int(r.uniform(38, 78))):
				a = -math.pi / 2 + (a + math.pi / 2) * 0.8 + r.uniform(-.35, .35)
				x1, y1 = x + N * 0.0125 * math.cos(a), y + N * 0.0125 * math.sin(a)
				d.line([(x, y), (x1, y1)], fill=(64, 50, 36, 255), width=int(N * .005))
				x, y = x1, y1
				for _ in range(3):
					L.append((x, y))
		r.shuffle(L)
		for i, (x, y) in enumerate(L):
			x, y = x + r.uniform(-1, 1) * N * .03, y + r.uniform(-1, 1) * N * .02
			if N * .06 < x < N * .94 and N * .06 < y < N * .94:
				ln = N * r.uniform(.035, .058)
				leaf_card(d, x, y, r.uniform(0, 6.3), ln, ln * 1.05, pal[r.integers(4)] * (0.5 + 0.65 * i / len(L)), N / 512, 2)
	card("ivy", dr)


# ------------------------------------------------------------------ road decals, water, macro noise


def x_decals():
	"""2 x 2 cells: round manhole, square cover, gully grate, yellow box / hydrant cover. Alpha = opacity."""
	n, ss = 256, 4
	N = n * ss
	page, hp = Image.new("RGBA", (N * 2, N * 2), (0, 0, 0, 0)), Image.new("L", (N * 2, N * 2), 128)
	d, hd = ImageDraw.Draw(page), ImageDraw.Draw(hp)

	def both(f, a, c, h):
		getattr(d, f)(a, fill=c + (255,))
		getattr(hd, f)(a, fill=h)
	q = lambda ox, oy, *v: [t * N + (ox if i % 2 == 0 else oy) * N for i, t in enumerate(v)]
	both("ellipse", q(0, 0, .04, .04, .96, .96), (50, 50, 52), 110)
	both("ellipse", q(0, 0, .09, .09, .91, .91), (104, 98, 92), 150)
	both("ellipse", q(0, 0, .12, .12, .88, .88), (70, 67, 64), 120)
	for i in range(7):
		for j in range(7):
			x, y = .17 + i * .11, .17 + j * .11
			if math.hypot(x - .5, y - .5) < .33:
				both("rectangle", q(0, 0, x - .036, y - .036, x + .036, y + .036), (112, 104, 96), 165)
	both("rectangle", q(1, 0, .03, .15, .97, .85), (52, 52, 54), 110)
	for i in range(2):
		x0 = .07 + i * .44
		both("rectangle", q(1, 0, x0, .19, x0 + .42, .81), (98, 94, 88), 150)
		for k in range(9):
			for j in range(6):
				x, y = x0 + .03 + k * .042, .23 + j * .095
				p = q(1, 0, x, y, x + .03, y + (.05 if (k + j) % 2 else .012))
				both("rectangle", p, (124, 116, 106), 175)
	both("rectangle", q(0, 1, .02, .2, .98, .8), (46, 46, 48), 118)
	both("rectangle", q(0, 1, .06, .24, .94, .76), (92, 84, 76), 150)
	for i in range(9):
		both("rectangle", q(0, 1, .10 + i * .092, .29, .15 + i * .092, .71), (8, 8, 9), 40)
	both("rectangle", q(1, 1, .2, .2, .8, .8), (58, 58, 60), 118)
	both("rectangle", q(1, 1, .25, .25, .75, .75), (190, 158, 38), 150)
	d.text((N * 1.5, N * 1.5), "H", font=font("LiberationSans-Bold", int(N * .4)), fill=(40, 38, 34, 255), anchor="mm")
	a = np.asarray(page.resize((n * 2, n * 2), Image.LANCZOS), F) / 255
	h = np.asarray(hp.resize((n * 2, n * 2), Image.LANCZOS), F) / 255
	g = noise(n * 2, n * 2, 6, 200, 0.7, "decg")
	rgb = a[..., :3] * (1 + 0.12 * g)[..., None]
	rgb = mix(rgb, col(112, 66, 40), sst(0.7, 2, noise(n * 2, n * 2, 4, 90, 0.9, "decr")) * 0.4)
	rgb = shade(rgb, h * 0.03, 1 / n, 1 / n, 0.5)
	write(Image.fromarray(u8(np.dstack([rgb, a[..., 3]])), "RGBA"), "decals_a.webp", 90)


def x_water():
	n = 512
	h = 0.6 * noise(n, n, 2, 12, 1.4, "wa") + 0.4 * noise(n, n, 8, 60, 1.5, "wb") + 0.16 * noise(n, n, 30, 160, 1.2, "wc")
	nx, ny = normal(h * 0.018, 1.0 / n, 1.0 / n, 1.0)
	f1, f2, _ = worley(n, 13, 13, "foam", 1.0, (noise(n, n, 2, 40, 1.1, "fx") * .22, noise(n, n, 2, 40, 1.1, "fy") * .22))
	foam = sst(0.25, 0.0, f2 - f1) * sst(-1, 0.6, noise(n, n, 2, 20, 1, "fm"))
	write(Image.fromarray(u8(np.dstack([nx * .5 + .5, ny * .5 + .5, foam])), "RGB"), "water_n.jpg", 90)


def x_macro():
	"""R large blotches, G medium blotches, B speckle, A cells: anti-tiling and weather in every shader."""
	n = 512
	c = [noise(n, n, 1, 8, 1.0, "mc0"), noise(n, n, 4, 40, 1.1, "mc1"), noise(n, n, 20, 200, 0.8, "mc2"), noise(n, n, 3, 14, 0.6, "mc3")]
	write(Image.fromarray(u8(np.dstack([0.5 + 0.2 * k for k in c])), "RGBA"), "macro.png")


# ------------------------------------------------------------------ facades: 1 bay x 1 floor each

#  Same order, names and sizes as tools/world/facades.json. The style index is written to UV2.y by the world bake.
FACADES = [
	("georgian", 2.8, 3.3), ("victorian_red", 2.7, 3.1), ("victorian_yellow", 2.7, 3.1), ("council", 3.2, 2.9),
	("deco_hotel", 3.4, 3.3), ("stucco_terrace", 2.8, 3.3), ("glass_curtain", 3.0, 3.6), ("brutalist", 3.4, 3.4),
	("mirror_office", 3.0, 3.6), ("warehouse_loft", 3.6, 3.8), ("stone_bank", 3.2, 3.8), ("tiled_office", 3.0, 3.4),
	("suburb_brick", 3.3, 2.8), ("suburb_render", 3.3, 2.8), ("blank_brick", 3.0, 3.0), ("tudor", 2.8, 2.8)]
# Layers 16.. = ground floor bay with a front door. The leaf is 0.9 m wide, y 0.14 .. 2.16, in the bay centre (painted by the shader).
DOORS = [0, 1, 2, 3, 5, 12, 13, 15]
ST = (186, 176, 154)


def leaf(c, kind="panel", depth=.10, top=2.6, frame=(226, 222, 212)):
	"""Front door in the bay centre: step, frame, white leaf, fanlight."""
	m = c.w / 2
	c.put(m - .54, 0, m + .54, top, (70, 64, 56), -depth, r=.8, m=.1)
	c.put(m - .53, .12, m + .53, top - .01, frame, -depth + .04, r=.5, m=.1, bevel=.012)
	c.put(m - .45, .14, m + .45, 2.16, (232, 232, 232), -depth + .01, r=.35, m=.1)
	c.glass(m - .45, 2.23, m + .45, top - .07, -depth)
	if kind == "panel":
		for x0, x1 in ((-.36, -.05), (.05, .36)):
			for y0, y1 in ((.28, .86), (1.04, 1.52), (1.62, 2.04)):
				c.put(m + x0, y0, m + x1, y1, mul=.72, add=-.012)
				c.put(m + x0 + .03, y0 + .03, m + x1 - .03, y1 - .03, mul=1.36, add=.016, bevel=.02)
		c.put(m - .13, .92, m + .13, .98, (190, 158, 84), -depth + .02, r=.3, m=.1)
	elif kind == "glazed":
		for x0, x1 in ((-.35, -.04), (.04, .35)):
			c.put(m + x0, .28, m + x1, .88, mul=.72, add=-.01)
			c.put(m + x0 + .03, .31, m + x1 - .03, .85, mul=1.36, add=.012, bevel=.02)
			c.put(m + x0, 1.06, m + x1, 2.04, (120, 60, 40), -depth, r=.2, m=.1)
			for j, k in enumerate(((190, 60, 50), (60, 120, 110), (214, 170, 70), (60, 90, 150))):
				c.put(m + x0 + .02, 1.08 + j * .235, m + x1 - .02, 1.30 + j * .235, k, r=.15, m=1.0, k=1)
	elif kind == "plank":
		for j in range(1, 6):
			c.put(m - .45 + j * .15 - .006, .14, m - .45 + j * .15 + .006, 2.16, mul=.5, add=-.006)
		for y in (.5, 1.75):
			c.put(m - .43, y - .04, m + .25, y + .04, (40, 40, 42), -depth + .02, r=.4, m=.1)
	else:
		c.put(m - .30, 1.15, m + .30, 2.02, (90, 100, 100), -depth, r=.2, m=1)
		c.put(m - .32, .3, m + .32, .9, mul=.85, add=-.006)
	c.shape(sst(.035, .025, np.hypot(c.x - m - .37, c.y - 1.02)), (200, 170, 96), h=-depth + .06, r=.25, m=.1)
	c.put(m - .62, 0, m + .62, .13, (168, 162, 150), .06, r=.8, m=.1, bevel=.02)


def f_georgian(c, door=False):
	c.brick(44, 8, YEL, (150, 140, 124), dark_hdr=0.15)
	c.dirt(0.38)
	x0, x1, y0, y1 = 0.8, 2.0, 0.70, 2.72
	if door:
		for x in (.62, 1.98):
			c.put(x, 0, x + .2, 2.62, (216, 208, 190), .05, r=.7, m=.1, bevel=.03)
			c.put(x - .03, 2.52, x + .23, 2.62, (222, 214, 196), .08, r=.7, m=.1, bevel=.02)
		leaf(c, "panel", .10, 2.62)
		g = np.abs(((np.arctan2(c.y - 2.2, c.x - 1.4) * 7 / math.pi) % 1) - .5)
		c.shape(sst(.10, .05, .5 - g) * (c.y > 2.2) * (c.m > .5), (226, 222, 212), add=.02, m=.1)
		c.ledge(.52, 2.62, 2.28, 2.78, .16, (222, 214, 196), drip=.4)
		k, t = np.abs(c.x - 1.4) / .92, (c.y - 2.78) / .30
		c.shape(((t > 0) & (t < 1 - k)).astype(F), (216, 208, 190), h=.13, m=.1)
		c.shape(((t > .15) & (t < .78 - k)).astype(F), mul=.75, add=-.05)
	else:
		t = (c.y - y1) / 0.30                      # flat arch of rubbed bricks that fan out
		inside = (t > 0) & (t < 1) & (np.abs(c.x - 1.4) < 0.6 + 0.14 * t)
		u = (c.x - 1.4) / (0.6 + 0.14 * t) * 7.5
		j = sst(0.42, 0.49, np.abs(u - np.round(u)))
		rr = rng("ga").random(32).astype(F)[(np.round(u) + 9).astype(int) % 32]
		c.shape(inside.astype(F), np.ones_like(c.a) * col(176, 98, 62) * (0.82 + 0.3 * rr)[..., None] * (1 - 0.35 * j)[..., None], h=0.012, r=0.8)
		c.put(x0 - .02, y0, x1 + .02, y1, (196, 188, 172), -0.04, r=0.7, m=0.1)
		c.sash(x0, y0, x1, y1, 3, 2)
		c.ledge(x0 - 0.1, y0 - 0.09, x1 + 0.1, y0 + 0.01, 0.05, ST)
	if not door:
		c.ledge(0, 0.0, 2.8, 0.13, 0.04, ST, drip=0.3)


def victorian(c, door, pal, band, dress):
	c.brick(41, 8, pal, (150, 138, 120), dark_hdr=0.35)
	c.dirt(0.30)
	for y in (.45, .60, 2.62):                      # polychrome bands
		if not door or y > 1:
			c.put(0, y, 2.7, y + .072, band, k=.72, m=0)
	x0, x1, y0, y1 = 0.72, 1.98, 0.66, 2.40
	if door:
		x0, x1, y1 = .81, 1.89, 2.52
		leaf(c, "glazed", .16, y1)
	else:
		c.put(x0 - .03, y0, x1 + .03, y1, (150, 90, 66), -0.05, m=0.1)
		c.sash(x0, y0, x1, y1, 1, 1)
		c.put(1.337, (y0 + y1) / 2, 1.363, y1 - 0.06, (226, 222, 212), -0.082, r=.5, m=.1)
		c.ledge(x0 - 0.14, y0 - 0.10, x1 + 0.14, y0 + 0.01, 0.06, dress)
		for x in (x0 - .04, x1 - .08):
			c.put(x, y0 - 0.22, x + 0.12, y0 - 0.10, dress, 0.04, m=0.1, bevel=0.03)
	c.drip(x0 - .16, x1 + .16, y1, .3, .25)
	c.put(x0 - 0.18, y1, x1 + 0.18, y1 + 0.27, dress, 0.03, r=0.8, m=0.1, bevel=0.03)
	c.put(x0 - 0.10, y1 + 0.06, x1 + 0.10, y1 + 0.20, mul=0.9, add=-0.008)
	c.put(1.27, y1 - 0.02, 1.43, y1 + 0.33, dress, 0.055, r=0.8, m=0.1, bevel=0.025)
	c.ledge(0, 2.98, 2.7, 3.1, 0.035, dress, drip=0.2)
	for k in range(12):
		x = 0.045 + k * 0.225
		c.put(x, 2.88, x + 0.11, 2.98, mul=1.12, add=0.025)


def f_victorian_red(c, door=False):
	victorian(c, door, RED, (196, 168, 120), ST)


def f_victorian_yellow(c, door=False):
	victorian(c, door, YEL + [(176, 146, 92)], (156, 76, 54), (206, 198, 180))


def f_council(c, door=False):
	c.brick(38, 14, [(134, 96, 74), (122, 84, 66), (144, 108, 84), (112, 80, 66)], (142, 134, 122), "stretcher")
	c.dirt(0.30)
	c.put(0, 0, 3.2, 0.24, (150, 146, 136), 0.05, r=0.85, m=0.1, bevel=0.015)
	if door:
		leaf(c, "flat", .08, 2.5, (120, 124, 122))
		c.window(2.25, 1.0, 2.95, 2.36, [], [1.98], 0.055, 0.055, (222, 220, 214), 0.07)
		c.put(.28, 1.2, .82, 2.2, (170, 172, 170), .03, r=.4, m=.1, bevel=.01)       # letter boxes
		for k in range(6):
			c.put(.32, 1.24 + k * .16, .78, 1.36 + k * .16, mul=.8, add=-.006)
			c.put(.42, 1.30 + k * .16, .68, 1.325 + k * .16, (24, 24, 26), .0, m=.1)
		c.ledge(.7, 2.52, 2.5, 2.70, .22, (164, 160, 150), drip=.6)
		return
	x0, x1 = 0.42, 2.78
	c.put(x0, 0.24, x1, 1.0, (214, 210, 200), -0.02, r=0.55, m=0.0)
	c.drip(x0, x1, 1.0, .4, .35)
	for x in np.linspace(x0, x1, 4):
		c.put(x - .02, 0.24, x + .02, 1.0, (190, 188, 180), 0.0, r=.5, m=.1)
	c.window(x0, 1.0, x1, 2.36, [x0 + .787, x0 + 1.573], [1.98], 0.055, 0.055, (222, 220, 214), 0.07)
	c.put(x0 - .05, .95, x1 + .05, 1.02, (170, 166, 156), .03, m=.1)
	c.put(0, 2.60, 3.2, 2.9, (156, 152, 142), .02, r=.85, m=.1)
	c.drip(0, 3.2, 2.9, 0.4, 0.4)


def f_deco_hotel(c, door=False):
	c.stucco((226, 221, 210), 0.0005, 0.03)
	for y in (0.32, 0.42, 0.52):
		c.put(0, y, 3.4, y + 0.035, mul=0.72, add=-0.014, soft=0.004)
	x0, x1, y0, y1 = 0.45, 2.95, 0.88, 2.46
	c.put(x0 - .12, y0 - .12, x1 + .12, y1 + .08, (240, 236, 226), 0.02, r=.6, m=.1, bevel=.02)
	c.dirt(0.13, (110, 100, 84))
	c.window(x0, y0, x1, y1, [x0 + .5, x1 - .5], [y0 + .4, y0 + .8, y0 + 1.2], 0.045, 0.028, (62, 92, 92), 0.09)
	for x in (x0 + .5, x1 - .5):
		c.put(x - .03, y0, x + .03, y1, (62, 92, 92), -.05, m=.1, bevel=.01)
	c.put(0, 2.60, 3.4, 2.76, (244, 241, 232), 0.13, r=0.55, m=0.1, bevel=0.03)
	c.put(0, 2.76, 3.4, 2.80, mul=0.7)
	for j in range(4):      # fluted panel at the bay joint
		x = -0.14 + j * 0.08
		c.put(x, 0.9, x + 0.035, 2.44, mul=0.78, add=-0.012)
	c.put(0, 3.1, 3.4, 3.3, (236, 232, 222), 0.03, m=0.0, bevel=0.02)


def f_stucco_terrace(c, door=False):
	c.stucco((232, 228, 218), .0004, .03)
	c.dirt(.12, (110, 100, 84))
	for y in (.45, .9, 1.35, 1.8, 2.25, 2.7):
		c.put(0, y, 2.8, y + .018, mul=.66, add=-.008)
	for k in range(6):
		for x in ((0,) if k % 2 else (.35, 2.45)):
			c.put(x - .009, .45 * k + .018, x + .009, .45 * k + .45, mul=.66, add=-.008)
	W, G = (242, 239, 231), (26, 27, 30)
	if door:
		leaf(c, "panel", .12, 2.6)
		for x in (.50, 2.10):                      # columns of the portico
			c.put(x, .13, x + .22, 2.55, W, .16, r=.55, m=.1, bevel=.09)
			c.put(x - .05, .0, x + .27, .16, W, .18, r=.55, m=.1, bevel=.02)
			c.put(x - .05, 2.47, x + .27, 2.58, W, .18, r=.55, m=.1, bevel=.02)
		c.put(.38, 2.58, 2.42, 2.86, W, .20, r=.55, m=.1, bevel=.03)
		c.put(.32, 2.86, 2.48, 2.95, W, .26, r=.55, m=.1, bevel=.03)
		c.put(0, 3.18, 2.8, 3.3, W, .06, r=.6, m=0, bevel=.03)
		return
	x0, x1, y0, y1 = .78, 2.02, .30, 2.50
	c.put(x0 - .18, y0, x1 + .18, y1 + .12, W, .035, r=.6, m=.1, bevel=.02)
	c.put(x0 - .08, y0, x1 + .08, y1 + .05, (226, 222, 212), .015, r=.6, m=.1, bevel=.02)
	c.window(x0, y0, x1, y1, [1.4], [y0 + .9, y0 + 1.5, y1 - .42], .07, .05, W, .10)
	c.put(1.35, y0, 1.45, y1 - .42, W, -.06, m=.1, bevel=.01)
	c.put(x0 - .30, y1 + .18, x1 + .30, y1 + .30, W, .15, r=.6, m=.1, bevel=.035)
	for x in (x0 - .22, x1 + .08):
		c.put(x, y1 - .06, x + .14, y1 + .18, W, .10, m=.1, bevel=.05)
	c.put(0, .0, 2.8, .18, W, .13, r=.6, m=.1, bevel=.03)
	c.put(0, .18, 2.8, .24, (222, 218, 208), .07, r=.6, m=.1)
	for k in range(23):                            # iron balcony
		x = .405 + k * .0905
		c.put(x - .008, .26, x + .008, 1.08, G, .12, r=.4, m=.1)
	for y, t in ((.28, .02), (.97, .012), (1.09, .03)):
		c.put(.38, y - t / 2, 2.42, y + t / 2, G, .13, r=.4, m=.1)
	for k in range(11):
		rr = np.hypot(c.x - .54 - k * .172, c.y - .62)
		c.shape(sst(.012, .006, np.abs(rr - .07)), G, h=.12, r=.4, m=.1)


def f_glass_curtain(c, door=False):
	c.a[:] = col(30, 34, 40)
	c.r[:] = 0.06
	c.glass(0, 0.75, 3.0, 3.6, 0.0)
	c.put(0, 0, 3.0, 0.75, (44, 54, 62), 0.0, r=0.12, m=0.1)
	c.put(0, .10, 3.0, .16, mul=1.3)
	for x in (0.0, 1.5):
		c.put(x - .035, 0, x + .035, 3.6, (128, 132, 136), 0.09, r=0.35, m=0.1, bevel=0.012)
		c.put(x - .008, 0, x + .008, 3.6, (60, 62, 66), 0.085, r=0.5, m=0.1)
	for y in (0.0, 0.75):
		c.put(0, y - .035, 3.0, y + .035, (120, 124, 128), 0.06, r=0.35, m=0.1, bevel=0.012)
	c.put(0, 2.9, 3.0, 2.93, (100, 104, 108), 0.03, r=0.35, m=0.1)


def f_brutalist(c, door=False):
	c.boards(24, (150, 145, 134))
	c.dirt(0.42)
	m, x0, x1, y0, y1 = 1.7, 0.5, 2.9, 1.0, 2.6
	d = np.maximum(np.abs(c.x - m) - 1.2, np.abs(c.y - 1.8) - 0.8)      # chamfered deep reveal
	c.h = c.h + 0.05 - 0.26 * np.clip(1 - d / 0.24, 0, 1)
	side = np.abs(c.y - 1.8) - .8 > np.abs(c.x - m) - 1.2
	c.a = c.a * np.where(d < 0.24, np.where(side, np.where(c.y > 1.8, .55, 1.12), .82), 1.0)[..., None]
	c.window(x0, y0, x1, y1, [x0 + .8, x0 + 1.6], [y0 + 1.2], 0.05, 0.05, (52, 48, 44), 0.24)
	c.put(0, 0, 3.4, 0.30, (138, 133, 122), 0.13, r=.85, bevel=.02)
	c.drip(0, 3.4, 0.0, 0.6, 0.5)
	for k in range(18):
		x = 0.55 + k * 0.13
		c.put(x, 0.38, x + 0.055, 0.70, mul=0.78, add=-0.03)
	for x in (0.13, 3.27):
		for y in (.8, 1.9, 3.0):
			c.shape(sst(.026, .018, np.hypot(c.x - x, c.y - y)), (70, 68, 62), add=-.025)


def f_mirror_office(c, door=False):
	fine = c.n(60, 500, 0.2, "gra")
	c.a[:] = col(110, 84, 74) * (1 + 0.20 * fine)[..., None]
	c.r[:] = 0.28
	c.put(0, 0, 3.0, 0.95, add=0.03)
	for x in (0, 1.5):
		c.put(x - .006, 0, x + .006, .95, mul=.35, add=-.012)
	c.put(0, .46, 3.0, .472, mul=.35, add=-.012)
	c.drip(0, 3.0, .92, .6, .2)
	c.glass(0, 0.95, 3.0, 3.6, 0.0)
	for x in (0.0, 0.75, 1.5, 2.25):
		c.put(x - .018, 0.95, x + .018, 3.6, (62, 46, 38), 0.035, r=0.3, m=0.1, bevel=0.006)
	for y in (0.95, 2.2, 3.6):
		c.put(0, y - .025, 3.0, y + .025, (62, 46, 38), 0.045, r=0.3, m=0.1, bevel=0.006)


def f_warehouse_loft(c, door=False):
	c.brick(51, 16, DRK + [(136, 76, 58), (124, 70, 54)], (118, 108, 96), "stretcher", dark_hdr=0)
	c.dirt(0.38)
	m, hw, x0, x1, y0, y1 = 1.8, 1.17, .63, 2.97, .72, 2.85
	arch = y1 + 0.26 - ((c.x - m) / hw) ** 2 * 0.26
	b = c.y - arch
	ang = c.x * 11.5
	ring = ((b > 0) & (b < 0.24) & (np.abs(c.x - m) < hw + 0.10)).astype(F)
	jt = sst(.40, .48, np.abs(ang - np.round(ang))) + (np.abs(b - .12) < .006)
	rr = rng("wa").random(64).astype(F)[(np.round(ang)).astype(int) % 64]
	c.shape(ring, np.ones_like(c.a) * col(150, 82, 58) * (0.75 + 0.4 * rr)[..., None] * (1 - .45 * np.clip(jt, 0, 1))[..., None], h=0.02)
	op = ((c.y > y0) & (b < 0) & (np.abs(c.x - m) < hw)).astype(F)
	keep = [k.copy() for k in (c.a, c.h, c.r, c.m)]
	FR = (54, 62, 58)
	c.window(x0, y0, x1, y1 + .30, [x0 + 2 * hw * k / 6 for k in range(1, 6)], [y0 + .39 * k for k in range(1, 7)], 0.05, 0.03, FR, 0.13)
	for k in (2, 4):
		x = x0 + 2 * hw * k / 6
		c.put(x - .03, y0, x + .03, y1 + .3, FR, -.09, m=.1)
	R = rng("whp").random((8, 8)).astype(F)                          # some panes are painted over or replaced
	pi, pj = np.clip(((c.x - x0) / hw * 3).astype(int), 0, 7), np.clip(((c.y - y0) / .39).astype(int), 0, 7)
	bad = (R[pj, pi] < 0.10) & (c.m > .5)
	c.a = np.where(bad[..., None], col(92, 98, 90), c.a)
	c.m = np.where(bad, 0.1, c.m)
	c.r = np.where(bad, 0.6, c.r)
	for a, k in ((c.a, 0), (c.h, 1), (c.r, 2), (c.m, 3)):
		o = op[..., None] if k == 0 else op
		a[...] = keep[k] * (1 - o) + a * o
	c.ledge(x0 - .1, y0 - .13, x1 + .1, y0 + .01, .06, (150, 142, 126))
	for y in (0.05, 0.12, 3.68):
		c.put(0, y, 3.6, y + .055, mul=1.18, add=.02)
	c.put(-.22, 0, .22, 3.8, add=0.04, mul=1.04, bevel=.01)


def f_stone_bank(c, door=False):
	c.ashlar(8, 4, (196, 186, 164), 0.02, 0.06)
	c.dirt(0.36, (54, 50, 44))
	m, x0, x1, y0, y1 = 1.6, .95, 2.25, 0.85, 2.95
	c.put(x0 - .24, y0 - .1, x1 + .24, y1 + .22, (204, 195, 174), .03, r=.75, m=0, bevel=.03)
	c.put(x0 - .12, y0, x1 + .12, y1 + .10, (186, 177, 156), .01, r=.75, m=0, bevel=.02)
	c.sash(x0, y0, x1, y1, 2, 2, (70, 62, 52))
	c.drip(x0 - .3, x1 + .3, y1 + .22, .4, .35)
	c.put(x0 - .33, y1 + .22, x1 + .33, y1 + .33, (206, 198, 178), .14, r=.75, m=0, bevel=.03)
	t, k = (c.y - y1 - .33) / .38, np.abs(c.x - m) / .98                 # pediment
	c.shape(((t > 0) & (t < 1 - k)).astype(F), (200, 191, 170), h=.13)
	c.shape(((t > .13) & (t < .80 - k)).astype(F), mul=.75, add=-.06)
	c.ledge(x0 - .28, y0 - .20, x1 + .28, y0 - .08, .10, (200, 191, 170), m=0)
	for j in range(9):                                              # balusters
		x = x0 - .16 + j * .19
		c.put(x, .28, x + .10, y0 - .22, (194, 185, 165), .04, bevel=.04)
	c.put(-.30, 0, .30, 3.8, (200, 191, 170), .10, r=.75, bevel=.03)    # fluted pilaster at the joint
	for j in range(5):
		c.put(-.21 + j * .092, .35, -.16 + j * .092, 3.55, mul=.72, add=-.03, soft=.01)
	c.put(0, 0, 3.2, .20, (204, 196, 176), .15, r=.75, bevel=.03)
	c.put(0, .20, 3.2, .26, (190, 181, 160), .08, r=.75)
	c.drip(0, 3.2, 0.0, .6, .4, (44, 40, 36))


def f_tiled_office(c, door=False):
	nx, ny = 30, 34
	u, v = c.x / 3.0 * nx, c.y / 3.4 * ny
	i, j = np.floor(u).astype(int) % nx, np.floor(v).astype(int) % ny
	R = rng("t70").random((ny, nx, 3)).astype(F)[j, i]
	e = np.minimum(np.minimum(u % 1, 1 - u % 1), np.minimum(v % 1, 1 - v % 1))
	g = sst(.03, .08, e)
	c.a = col(206, 200, 184) * (.86 + .22 * R[..., :1]) * np.ones_like(c.a)
	c.a = mix(np.ones_like(c.a) * col(104, 98, 88), c.a, g)
	gone = R[..., 1] < .022
	c.a = np.where(gone[..., None], col(128, 120, 108) * (1 + .1 * c.n(30, 300, .4, "ce"))[..., None], c.a)
	c.h = g * .004 * ~gone + .0006 * (R[..., 2] - .5) * (u % 1)
	c.r = np.where(gone, .9, .22 + .5 * (1 - g))
	c.dirt(.32)
	c.put(0, .32, 3.0, 1.08, (196, 190, 176), -.01, r=.35, m=0.0)
	for x in (0, 1.5):
		c.put(x - .03, .32, x + .03, 1.08, (150, 150, 146), .01, r=.4, m=.1)
	c.drip(0, 3.0, 1.08, .7, .4)
	c.window(0, 1.08, 3.0, 2.70, [0, .75, 1.5, 2.25], [2.25], .04, .045, (164, 164, 158), .05)
	c.put(0, 2.70, 3.0, 2.76, (150, 150, 146), .03, r=.4, m=.1)


def casement(c, x0, y0, x1, y1, n, vent=.36, c_=(232, 232, 228), lead=False):
	xs = [x0 + (x1 - x0) * k / n for k in range(1, n)]
	c.window(x0, y0, x1, y1, xs, [y1 - vent], .065, .075, c_, .08)
	if lead:
		g = np.minimum(np.abs(((c.x + c.y * .62) / .17) % 1 - .5), np.abs(((c.x - c.y * .62) / .17) % 1 - .5))
		c.shape(sst(.045, .02, g) * (c.m > .5), (52, 52, 54), add=.004, r=.5, m=.1)


def soldier(c, x0, x1, y, h=.225, pal=(148, 86, 62)):
	"""Course of upright bricks over an opening."""
	n = int((x1 - x0) / .075)
	c.put(x0, y, x1, y + h, (164, 154, 138), 0, r=.9, m=0)
	r = rng("sold")
	for k in range(n):
		x = x0 + (x1 - x0) * k / n
		c.put(x + .005, y + .008, x + (x1 - x0) / n - .005, y + h - .008, tuple(np.array(pal) * r.uniform(.78, 1.12)), .008, r=.85, m=0)


def f_suburb_brick(c, door=False):
	c.brick(37, 15, [(150, 88, 64), (138, 78, 58), (160, 100, 74), (124, 72, 58), (146, 96, 76)], (164, 154, 138), "stretcher")
	c.dirt(.22)
	if door:
		leaf(c, "glazed", .10, 2.42, (234, 234, 230))
		c.window(2.35, .95, 2.95, 2.1, [], [], .055, .05, (234, 234, 230), .07)      # small hall window
		c.ledge(2.30, .88, 3.0, .96, .05, (214, 212, 206))
		c.ledge(.75, 2.44, 2.55, 2.60, .30, (226, 224, 216), drip=.3)                # flat porch roof
		for x in (.80, 2.38):
			c.put(x, .1, x + .11, 2.44, (232, 230, 224), .12, r=.5, m=.1, bevel=.03)
		c.put(.42, 1.75, .62, 2.02, (40, 40, 42), .08, r=.4, m=.1, bevel=.03)        # porch lamp, always lit
		c.put(.46, 1.79, .58, 1.98, (255, 226, 160), .10, r=.3, m=.1)
		return
	x0, x1, y0, y1 = .55, 2.75, .85, 2.15
	soldier(c, x0 - .06, x1 + .06, y1)
	casement(c, x0, y0, x1, y1, 3)
	c.ledge(x0 - .07, y0 - .07, x1 + .07, y0 + .01, .05, (214, 212, 206), r=.6)


def f_suburb_render(c, door=False):
	c.stucco((224, 219, 208), .0022, .035)
	peb = spots(1024, 2600, 1, 2.4, "peb", 1)
	c.a = c.a * (1 - .16 * peb)[..., None]
	c.h += .002 * peb
	c.shape(cracks(1024, 3, "whcr", .01, .4), mul=.7)
	c.dirt(.18, (96, 90, 74))
	T = (150, 80, 58)
	if door:
		leaf(c, "panel", .16, 2.40)
		m = 1.65
		q = np.hypot((c.x - m), np.maximum(c.y - 1.85, 0))                           # round brick arch
		c.shape(((q > .62) & (q < .84) & (c.y > .1)).astype(F), np.ones_like(c.a) * col(*T) * (.86 + .28 * (np.sin(np.where(c.y > 1.85, np.arctan2(c.y - 1.85, c.x - m) * 9, c.y * 13) * 4) > -.8))[..., None], h=.03, r=.85, m=.1)
		c.window(2.62, 1.05, 3.08, 2.05, [], [], .05, .05, (236, 236, 232), .07)
		return
	x0, x1, y0, y1 = .55, 2.75, .85, 2.15
	c.put(x0 - .12, y0 - .1, x1 + .12, y1 + .12, (240, 238, 232), .015, r=.65, m=.1, bevel=.012)
	casement(c, x0, y0, x1, y1, 3, .36, (236, 236, 232), True)
	c.ledge(x0 - .1, y0 - .09, x1 + .1, y0 + .01, .06, T, drip=.5)


def f_blank_brick(c, door=False):
	"""Party wall."""
	c.brick(40, 9, RED[1:3] + YEL[1:4] + DRK[2:4] + [(150, 108, 78)], (146, 136, 120), dark_hdr=.3, spall=1.0)
	pa = sst(.9, 1.1, c.n(1, 5, 1.0, "pa") + .3 * c.n(5, 60, 1.0, "pb"))      # old render that is left
	c.shape(pa * .85, np.ones_like(c.a) * col(168, 158, 140) * (1 + .06 * c.n(4, 90, 1, "pc"))[..., None], add=.006, r=.9)
	c.dirt(.5)
	c.moss(.35)


def f_tudor(c, door=False):
	c.stucco((226, 216, 194), .0012, .04)
	c.dirt(.18, (110, 98, 76))
	g = c.n(6, 160, .9, "wg", 1, .1)
	T = np.ones_like(c.a) * col(50, 40, 34) * (1 + .16 * g)[..., None]

	def beam(x0, y0, x1, y1, w=.13):
		for ox in (-2.8, 0, 2.8):
			dx, dy = x1 - x0, y1 - y0
			l = math.hypot(dx, dy)
			t = ((c.x - x0 - ox) * dx + (c.y - y0) * dy) / l
			d = np.abs((c.x - x0 - ox) * dy - (c.y - y0) * dx) / l
			c.shape(sst(w / 2 + .006, w / 2 - .002, d + .004 * g) * (t > 0) * (t < l), T, h=.03, r=.8, m=.1)
	beam(0, .1, 2.8, .1, .20)
	beam(0, 2.55, 2.8, 2.55, .15)
	xa, xb = .55, 2.25
	for x in (0, xa, xb):
		beam(x, 0, x, 2.8, .15)
	beam(0, 1.45, xa, 1.45, .11)
	beam(xb, 1.45, 2.8, 1.45, .11)
	beam(.04, 1.4, .5, .2)
	beam(2.3, .2, 2.76, 1.4)
	if door:
		leaf(c, "plank", .10, 2.44, (60, 48, 40))
		return
	for x in (.98, 1.4, 1.82):
		beam(x, .1, x, .86, .10)
	beam(xa, .88, xb, .88, .12)
	c.window(xa + .08, .95, xb - .08, 2.46, [1.15, 1.65], [], .06, .07, (54, 43, 36), .06)
	q = np.minimum(np.abs(((c.x + c.y * .62) / .15) % 1 - .5), np.abs(((c.x - c.y * .62) / .15) % 1 - .5))
	c.shape(sst(.05, .02, q) * (c.m > .5), (44, 44, 46), add=.004, r=.5, m=.1)


def one_facade(k):
	i, door = (k, False) if k < 16 else (DOORS[k - 16], True)
	name, w, h = FACADES[i]
	c = Wall(w, h, 1024, 1024, "f_" + name)
	globals()["f_" + name](c, door)
	a, n = c.out(1.0, .6, .45)
	return k, a, np.asarray(Image.fromarray(n).resize((512, 512), Image.BOX))


def atlas(res, cols, rows, fa, fn, q=84):
	res = sorted(res, key=lambda t: t[0])
	for k, (f, mode) in enumerate(((fa, "RGBA"), (fn, "RGB"))):
		H, W = res[0][1 + k].shape[:2]
		im = Image.new(mode, (W * cols, H * rows))
		for i, *t in res:
			im.paste(Image.fromarray(t[k], mode), (i % cols * W, i // cols * H))
		write(im, f, q, (cols, rows))


# ------------------------------------------------------------------ rooms behind the windows


def one_room(i):
	"""Ray-trace a small box room. The camera is one room depth before the window (see the facade shader)."""
	n = 384
	r = rng("room%d" % i)
	y, x = np.mgrid[0:n, 0:n].astype(F)
	x, y = (x + .5) / n * 2 - 1, 1 - (y + .5) / n * 2
	D = np.dstack([x, y, np.ones_like(x)])
	O = np.array([0, 0, -1], F)
	office = i >= 10
	walls = [(196, 170, 128), (150, 168, 150), (188, 134, 108), (150, 150, 176), (206, 190, 160), (170, 96, 84), (128, 158, 168), (200, 176, 96), (176, 140, 160), (210, 204, 190)]
	wall = np.array(walls[i % 10] if not office else (206, 208, 206), F) / 255
	floor_c = np.array([(104, 70, 44), (120, 48, 44), (92, 84, 76), (74, 82, 100)][i % 4] if not office else (92, 98, 110), F) / 255
	# Enclosing box: x +-1, y +-1, z 0..1.
	tx = (np.sign(x) - 0) / np.where(np.abs(x) < 1e-4, 1e-4, x)
	ty = np.sign(y) / np.where(np.abs(y) < 1e-4, 1e-4, y)
	t = np.minimum(np.minimum(np.abs(tx), np.abs(ty)), 2.0)
	P = O + D * t[..., None]
	side, back = np.abs(tx) <= t + 1e-5, t >= 2 - 1e-5
	N = np.zeros_like(P)
	N[..., 0] = np.where(side & ~back, -np.sign(x), 0)
	N[..., 1] = np.where(~side & ~back, -np.sign(y), 0)
	N[..., 2] = np.where(back, -1, 0)
	C = np.where((N[..., 1] > .5)[..., None], floor_c, np.where((N[..., 1] < -.5)[..., None], col(214, 210, 200), wall))
	h = P[..., 0] * back + P[..., 2] * 2 * (~back)
	if not office:
		st = (np.sin(h * 40) > .2) if i % 3 == 0 else ((np.sin(h * 26) * np.sin(P[..., 1] * 26)) > .45 if i % 3 == 1 else np.zeros_like(back))
		C = np.where(((N[..., 1] == 0) & st)[..., None], C * .84, C)
		C = np.where(((N[..., 1] == 0) & (P[..., 1] < -.88))[..., None], col(226, 222, 210), C)
		C = np.where(((N[..., 1] > .5) & (np.hypot(P[..., 0], (P[..., 2] - .45) * 2) < .62))[..., None], np.array(walls[(i * 3 + 5) % 10], F) / 255 * .7, C)
	else:
		tl = ((P[..., 0] * 4) % 1 < .04) | ((P[..., 2] * 8) % 1 < .06)
		C = np.where(((N[..., 1] < -.5) & tl)[..., None], C * .7, C)
	E = np.zeros_like(C)
	T = t.copy()

	def box(x0, x1, y0, y1, z0, z1, c, em=0.0):
		nonlocal T
		with np.errstate(divide="ignore", invalid="ignore"):
			a = (np.array([x0, y0, z0], F) - O) / D
			b = (np.array([x1, y1, z1], F) - O) / D
		lo, hi = np.minimum(a, b), np.maximum(a, b)
		tn, tf = lo.max(-1), hi.min(-1)
		hit = (tn < tf) & (tn > 0) & (tn < T)
		ax = lo.argmax(-1)
		c = np.array(c, F) / 255
		C[hit] = c
		E[hit] = c * em
		for k in range(3):
			q = hit & (ax == k)
			nn = np.zeros(3, F)
			N[q] = nn
			N[..., k][q] = -np.sign(D[..., k][q])
		T = np.where(hit, tn, T)
		P[hit] = (O + D * tn[..., None])[hit]
	pc = lambda: tuple(int(v) for v in r.uniform(60, 215, 3))
	if not office:
		s = 1 if r.random() < .5 else -1
		k = i % 5
		wd = (110, 72, 44)
		if k in (0, 3):          # living room: sofa, lamp, TV
			c = pc()
			box(-.75, .35, -1, -.62, .62, .95, c); box(-.75, .35, -1, -.32, .86, .98, tuple(v * .8 for v in c))
			box(-.86, -.72, -1, -.48, .6, .97, tuple(v * .9 for v in c)); box(.33, .47, -1, -.48, .6, .97, tuple(v * .9 for v in c))
			for q in (-.55, -.1, .15):
				box(q, q + .2, -.62, -.42, .78, .86, pc())
			box(-.3, .15, -.82, -.77, .28, .48, wd)
			box(.62, .92, -1, -.55, .7, .95, wd); box(.75, .79, -.55, -.2, .8, .84, (60, 50, 40)); box(.64, .90, -.2, .08, .72, .92, (255, 214, 140), 2.2)
		elif k == 1:             # kitchen
			box(-1, 1, -1, -.18, .78, 1, (226, 222, 210)); box(-1, 1, -.18, -.12, .75, 1, (70, 62, 56))
			for q in np.arange(-.95, .9, .32):
				box(q, q + .29, .28, .82, .84, 1, (232, 226, 212)); box(q, q + .29, -.9, -.26, .77, .8, (214, 208, 194))
			box(.55, .98, -1, .45, .7, 1, (206, 210, 212)); box(-.3, 0, -.12, .16, .85, .95, (180, 60, 50)); box(-.6, -.5, -.12, .06, .85, .95, (90, 140, 90))
			box(-.9, .5, .20, .25, .84, .96, (255, 240, 210), 2.0)
		elif k == 2:             # bedroom
			c = pc()
			box(-.6, .6, -1, -.6, .35, .98, c); box(-.62, .62, -1, -.12, .95, 1, wd); box(-.5, -.05, -.6, -.48, .8, .95, (236, 234, 228)); box(.05, .5, -.6, -.48, .8, .95, (236, 234, 228))
			box(.7, .95, -1, -.5, .8, 1, wd); box(.76, .9, -.5, -.18, .86, .95, (255, 196, 120), 2.4)
			box(-1, -.72, -1, .55, .55, .95, wd)
		else:                    # study: book shelves
			box(-.95, .3, -1, .7, .88, 1, wd)
			for q in np.arange(-.9, .6, .3):
				z = -.92
				while z < .25:
					w = r.uniform(.03, .07)
					box(z, z + w, q, q + r.uniform(.15, .24), .84, .9, pc()); z += w + .004
			box(.4, .95, -.45, -.38, .5, .95, wd); box(.55, .8, -.3, .02, .85, .9, (120, 170, 255), 1.4)
		for q in range(2 + i % 2):      # pictures
			px, py, w, hh = r.uniform(-.8, .55), r.uniform(.1, .45), r.uniform(.2, .38), r.uniform(.2, .34)
			box(px, px + w, py, py + hh, .975, .999, (40, 32, 26)); box(px + .03, px + w - .03, py + .03, py + hh - .03, .97, .99, pc())
		box(-.02, .02, .72, 1, .48, .52, (60, 56, 50)); box(-.15, .15, .55, .74, .38, .62, (255, 224, 160), 2.6)
		L = np.array([0, .5, .45], F)
	else:
		for q in (.1, .45, .8):
			box(-.7, -.15, .985, 1, q, q + .14, (240, 246, 255), 2.4); box(.15, .7, .985, 1, q, q + .14, (240, 246, 255), 2.4)
		for z in (.85, .5):
			for q in (-.85, -.2, .45):
				box(q, q + .5, -.5, -.45, z - .1, z + .1, (170, 150, 124)); box(q + .12, q + .36, -.38, -.12, z, z + .03, (30, 34, 40)); box(q + .15, q + .33, -.35, -.15, z - .02, z - .005, (110, 160, 220), .9)
				box(q + .18, q + .32, -.9, -.4, z - .28, z - .2, (40, 44, 58))
		if i % 2:
			box(-1, 1, -.4, .1, .93, .96, (120, 130, 150))
		else:
			box(.5, .95, -1, .3, .9, 1, (150, 154, 158)); box(-.9, -.75, -1, -.2, .9, 1, (70, 120, 60))
		box(-.4, .3, .1, .5, .985, .999, (236, 238, 240)); box(-.3, .1, .2, .24, .98, .99, pc()); box(-.3, .0, .32, .35, .98, .99, pc())
		L = np.array([0, .7, .5], F)
	V = L - P
	d = np.sqrt((V ** 2).sum(-1)) + 1e-3
	lam = np.clip((N * V).sum(-1) / d, 0, 1)
	I = .34 + .85 * lam / (.35 + d * d) * (1.0 if not office else 1.15)
	ao = 1 - .4 * np.exp(-7 * np.minimum(1 - np.abs(P[..., 0]) + .5 * (~back & side), 1 - np.abs(P[..., 1]) + .5 * (~back & ~side)))
	o = C * (I * ao)[..., None] + E * .5
	o = np.clip(o * 1.05, 0, 1.6)
	o = o / (1 + .28 * o)
	return i, np.asarray(Image.fromarray(u8(o)).resize((256, 256), Image.LANCZOS))


# ------------------------------------------------------------------ shops: 6.0 x 3.8 m, y up


_fonts = {}


def font(name, size):
	k = (name, size)
	if k not in _fonts:
		for d in ("/usr/share/fonts/truetype/liberation/%s.ttf", "/usr/share/fonts/truetype/freefont/%s.ttf", "/usr/share/fonts/truetype/dejavu/%s.ttf", "/usr/share/fonts/truetype/crosextra/%s.ttf", "/usr/share/fonts/opentype/inter/%s.otf", "/usr/share/fonts/opentype/tlwg/%s.otf"):
			if os.path.exists(d % name):
				_fonts[k] = ImageFont.truetype(d % name, size)
				break
		else:
			_fonts[k] = ImageFont.load_default(size)
	return _fonts[k]


class Shop:
	W, H = 2048, 1024

	def __init__(s, seed):
		s.im, s.em, s.hm = Image.new("RGB", (s.W, s.H), (60, 58, 56)), Image.new("L", (s.W, s.H), 0), Image.new("L", (s.W, s.H), 100)
		s.d, s.e, s.z = ImageDraw.Draw(s.im), ImageDraw.Draw(s.em), ImageDraw.Draw(s.hm)
		s.r = rng(seed)
		s.seed = seed
		s.glass = []

	def p(s, x, y):
		return (x / 6.0 * s.W, (1 - y / 3.8) * s.H)

	def rect(s, x0, y0, x1, y1, c, e=0.0, h=None, outline=None, w=0):
		b = [*s.p(x0, y1), *s.p(x1, y0)]
		if b[2] <= b[0] or b[3] <= b[1]:
			return
		s.d.rectangle(b, fill=tuple(int(v) for v in c), outline=outline, width=w)
		s.e.rectangle(b, fill=int(e * 255))
		if h is not None:
			s.z.rectangle(b, fill=int(h))

	def poly(s, pts, c, e=0.0):
		q = [s.p(*t) for t in pts]
		s.d.polygon(q, fill=tuple(int(v) for v in c))
		s.e.polygon(q, fill=int(e * 255))

	def oval(s, x0, y0, x1, y1, c, e=0.0):
		b = [*s.p(x0, y1), *s.p(x1, y0)]
		s.d.ellipse(b, fill=tuple(int(v) for v in c))
		s.e.ellipse(b, fill=int(e * 255))

	def text(s, t, x0, y0, x1, y1, f, c, e=0.0, stroke=0, sc=(0, 0, 0), h=None, align="mm", fit=1.0):
		bw, bh = (x1 - x0) / 6 * s.W * fit, (y1 - y0) / 3.8 * s.H * fit
		k = 200
		b = font(f, k).getbbox(t)
		size = int(min(bw / max(b[2] - b[0], 1), bh / max(b[3] - b[1], 1)) * k)
		fo = font(f, max(size, 8))
		b = fo.getbbox(t)
		cx, cy = s.p((x0 + x1) / 2, (y0 + y1) / 2)
		o = (cx - (b[0] + b[2]) / 2, cy - (b[1] + b[3]) / 2)
		s.d.text(o, t, font=fo, fill=c, stroke_width=stroke, stroke_fill=sc)
		if e > 0:
			s.e.text(o, t, font=fo, fill=int(e * 255), stroke_width=stroke)
		if h is not None:
			s.z.text(o, t, font=fo, fill=int(h), stroke_width=stroke)

	def neon(s, pts, c, w=10, e=1.0):
		q = [s.p(*t) for t in pts]
		s.d.line(q, fill=tuple(int(v * .5) for v in c), width=w * 2, joint="curve")
		s.d.line(q, fill=c, width=w, joint="curve")
		s.d.line(q, fill=tuple(min(255, int(v * .5 + 128)) for v in c), width=max(2, w // 3), joint="curve")
		s.e.line(q, fill=int(e * 255), width=w + 2, joint="curve")

	def frame(s, body, trim, fascia, riser, fe=0.5, lights=True, sign=None):
		"""Pilasters, cornice, fascia and stall riser."""
		s.body = body
		s.rect(0, 0, 6, 3.8, body, 0, 120)
		s.rect(0, 0, 6, .06, (70, 68, 64), 0, 110)
		s.rect(.32, 2.98, 5.68, 3.62, fascia, fe, 170)
		s.rect(.32, 2.98, 5.68, 3.02, trim, 0, 180)
		s.rect(0, 3.62, 6, 3.72, trim, 0, 220)
		s.rect(0, 3.72, 6, 3.8, tuple(v * .8 for v in trim), 0, 200)
		for x in (0, 5.68):
			s.rect(x, 0, x + .32, 3.62, body, 0, 170)
			s.rect(x + .06, .5, x + .26, 2.8, tuple(v * .86 for v in body), 0, 150)
			s.rect(x + .09, .53, x + .23, 2.77, body, 0, 165)
			s.rect(x - .0, 2.86, x + .32, 3.62, trim, 0, 210)
			s.rect(x + .06, 2.95, x + .26, 3.5, tuple(v * .85 for v in trim), 0, 190)
			s.rect(x, 0, x + .32, .34, tuple(v * .75 for v in body), 0, 185)
		s.riser = riser

	def window(s, x0, x1, y0=.55, y1=2.88, back=(214, 196, 160), e=.8, bars=(), fc=(210, 206, 196), fill=None):
		"""Riser + window opening. Calls fill(x0, x1, y0, y1) to draw the display."""
		s.rect(x0, .06, x1, y0, s.riser, 0, 130)
		n = max(1, int((x1 - x0) / .9))
		for k in range(n):
			a = x0 + (x1 - x0) * k / n
			s.rect(a + .07, .16, a + (x1 - x0) / n - .07, y0 - .1, tuple(v * .8 for v in s.riser), 0, 118)
			s.rect(a + .09, .18, a + (x1 - x0) / n - .09, y0 - .12, s.riser, 0, 124)
		s.rect(x0, y0 - .06, x1, y1, fc, 0, 140)
		g = (x0 + .06, y0 + .02, x1 - .06, y1 - .06)
		s.interior(*g, back, e)
		if fill:
			fill(*g)
		s.mask(g, 60)
		for b in bars:
			x = x0 + (x1 - x0) * b
			s.rect(x - .025, y0, x + .025, y1 - .04, fc, 0, 140)
		s.glass.append(g)

	def mask(s, g, h):
		s.z.rectangle([*s.p(g[0], g[3]), *s.p(g[2], g[1])], fill=h)

	def interior(s, x0, y0, x1, y1, back, e):
		"""Back wall, floor, ceiling strip lights."""
		b = np.array(back, F)
		n = 24
		for k in range(n):
			t = k / n
			s.rect(x0, y0 + (y1 - y0) * t, x1, y1, b * (.60 + .45 * t), e * (.62 + .38 * t))
		s.poly([(x0, y0), (x1, y0), (x1 - .25, y0 + .32), (x0 + .25, y0 + .32)], b * .42, e * .55)
		s.poly([(x0, y1), (x1, y1), (x1 - .3, y1 - .28), (x0 + .3, y1 - .28)], (226, 224, 214), e * .85)
		m = max(1, int((x1 - x0) / 1.0))
		for k in range(m):
			c = x0 + (x1 - x0) * (k + .5) / m
			s.poly([(c - .26, y1 - .06), (c + .26, y1 - .06), (c + .2, y1 - .2), (c - .2, y1 - .2)], (255, 252, 240), 1.0)

	def door(s, x0, x1, c, back=(206, 188, 154), e=.7, glass=True, sign="OPEN", sc=(255, 60, 70)):
		s.rect(x0, .06, x1, 2.88, tuple(v * .55 for v in c), 0, 90)
		s.rect(x0 + .04, .08, x1 - .04, 2.28, c, 0, 105)
		s.rect(x0 + .04, 2.34, x1 - .04, 2.84, tuple(v * .8 for v in c), 0, 105)
		s.interior(x0 + .09, 2.39, x1 - .09, 2.79, back, e)
		s.text(str(int(s.r.integers(2, 240))), x0 + .3, 2.5, x1 - .3, 2.7, "LiberationSerif-Bold", (245, 235, 200), .8)
		g = (x0 + .15, .62 if glass else 1.2, x1 - .15, 2.18)
		s.interior(*g, back, e)
		for k in range(3):
			a = g[0] + .06 + k * .22
			s.rect(a, g[1] + .1, a + .14, g[1] + .1 + s.r.uniform(.3, .7), np.array(back) * s.r.uniform(.35, .7), e * .6)
		s.mask(g, 60)
		s.glass.append(g)
		s.rect(x0 + .15, .18, x1 - .15, .5, tuple(v * .85 for v in c), 0, 96)
		s.rect(x1 - .13, 1.0, x1 - .09, 1.45, (206, 196, 160), 0, 170)
		if sign:
			s.rect(g[0] + .06, 1.62, g[2] - .06, 1.84, (18, 16, 20), 0)
			s.text(sign, g[0] + .08, 1.64, g[2] - .08, 1.82, "LiberationSans-Bold", sc, 1.0)

	# goods
	def shelf(s, x0, x1, y, kind, h=.3, e=.75, pal=None, board=(120, 92, 62)):
		r = s.r
		pal = pal or [(206, 44, 40), (240, 190, 40), (38, 104, 190), (46, 150, 78), (240, 236, 226), (236, 120, 40), (120, 52, 140), (30, 34, 44)]
		x = x0
		while x < x1 - .03:
			c = np.array(pal[r.integers(len(pal))], F) * r.uniform(.8, 1.1)
			c = np.clip(c, 0, 255)
			if kind == "bottle":
				w, q = r.uniform(.055, .075), h * r.uniform(.75, .95)
				s.rect(x, y, x + w, y + q * .62, c, e)
				s.poly([(x, y + q * .62), (x + w, y + q * .62), (x + w * .66, y + q * .76), (x + w * .34, y + q * .76)], c, e)
				s.rect(x + w * .34, y + q * .76, x + w * .66, y + q, c * .8, e)
				s.rect(x + .004, y + q * .18, x + w - .004, y + q * .44, (236, 228, 204), e)
				s.rect(x + w * .12, y + .02, x + w * .24, y + q * .6, np.minimum(c * 1.6 + 30, 255), e)
			elif kind == "can":
				w, q = .06, h * .5
				for j in range(2):
					s.rect(x, y + j * q, x + w, y + j * q + q * .94, c, e)
					s.rect(x, y + j * q + q * .3, x + w, y + j * q + q * .6, np.clip(c * .4 + 140, 0, 255), e)
			elif kind == "box":
				w, q = r.uniform(.10, .19), h * r.uniform(.55, .95)
				s.rect(x, y, x + w, y + q, c, e)
				s.rect(x + w * .12, y + q * .5, x + w * .88, y + q * .8, np.clip(255 - c * .4, 0, 255), e)
				s.rect(x + w * .2, y + q * .15, x + w * .6, y + q * .35, c * .5, e)
			elif kind == "bag":
				w, q = r.uniform(.12, .17), h * r.uniform(.7, .95)
				s.poly([(x, y), (x + w, y), (x + w * .95, y + q), (x + w * .05, y + q)], c, e)
				s.oval(x + w * .15, y + q * .3, x + w * .85, y + q * .75, np.clip(c * .3 + 170, 0, 255), e)
			elif kind == "small":
				w, q = .05, h * r.uniform(.3, .6)
				s.rect(x, y, x + w, y + q, c, e)
			else:
				w = .1
			x += w + r.uniform(.006, .02)
		s.rect(x0 - .02, y - .035, x1 + .02, y, board, e * .8)
		s.rect(x0 - .02, y - .12, x1 + .02, y - .035, np.array(board) * .35, e * .35)

	def poster(s, x, y, w, h, t, bg, fg, e=.55, f="LiberationSans-Bold"):
		s.rect(x, y, x + w, y + h, bg, e)
		L = t.split("|")
		for k, q in enumerate(L):
			a = y + h - h * (k + 1) / len(L)
			s.text(q, x + .03, a + .02, x + w - .03, a + h / len(L) - .02, f, fg, e)

	def star(s, x, y, rad, t, c=(255, 226, 40), fg=(200, 20, 20), e=.7):
		p = [(x + rad * (1 if k % 2 else .78) * math.cos(k * math.pi / 12), y + rad * (1 if k % 2 else .78) * math.sin(k * math.pi / 12)) for k in range(24)]
		s.poly(p, c, e)
		s.text(t, x - rad * .65, y - rad * .4, x + rad * .65, y + rad * .4, "LiberationSans-Bold", fg, e)

	def person(s, x, y, h, c=(44, 40, 44), e=.3):
		"""Shape of somebody inside."""
		k = h / 1.7
		s.poly([(x - .22 * k, y), (x - .25 * k, y + 1.15 * k), (x - .15 * k, y + 1.4 * k), (x + .15 * k, y + 1.4 * k), (x + .25 * k, y + 1.15 * k), (x + .22 * k, y)], c, e)
		s.oval(x - .105 * k, y + 1.42 * k, x + .105 * k, y + 1.7 * k, (150, 110, 88), e)
		s.oval(x - .115 * k, y + 1.55 * k, x + .115 * k, y + 1.74 * k, (40, 30, 26), e)

	def counter(s, x0, x1, y0, h, c, e=.6):
		s.rect(x0, y0, x1, y0 + h, c, e)
		s.rect(x0, y0 + h - .05, x1, y0 + h, np.clip(np.array(c) * 1.5, 0, 255), e)

	def pendant(s, x, y1, y, c=(255, 214, 140)):
		s.rect(x - .006, y, x + .006, y1, (40, 36, 32), .3)
		s.poly([(x - .13, y - .1), (x + .13, y - .1), (x + .05, y + .02), (x - .05, y + .02)], (60, 50, 42), .5)
		s.oval(x - .08, y - .17, x + .08, y - .06, c, 1.0)

	def shutter(s, x0, x1, c=(134, 138, 142), y1=2.98):
		s.rect(x0, .06, x1, y1, c, 0, 110)
		n = int((y1 - .06) / .075)
		for k in range(n):
			y = .06 + k * .075
			s.rect(x0, y, x1, y + .02, tuple(v * .58 for v in c), 0, 84)
			s.rect(x0, y + .05, x1, y + .066, tuple(min(v * 1.14, 255) for v in c), 0, 124)
		s.rect(x0, .06, x1, .16, tuple(v * .7 for v in c), 0, 130)
		s.rect((x0 + x1) / 2 - .12, .09, (x0 + x1) / 2 + .12, .14, (40, 40, 42), 0, 140)
		for x in (x0, x1 - .06):
			s.rect(x, .06, x + .06, y1, tuple(v * .5 for v in c), 0, 140)

	def paint(s, fn):
		"""Spray paint: drawn on its own layer, slightly soft, over the shutter slats."""
		la = Image.new("RGBA", (s.W, s.H), (0, 0, 0, 0))
		fn(ImageDraw.Draw(la))
		la = la.filter(ImageFilter.GaussianBlur(1.6))
		sl = s.im.convert("L")
		s.im.paste(Image.composite(la.convert("RGB"), s.im, la.getchannel("A").point(lambda v: int(v * .92))))
		k = np.asarray(sl, F)[..., None] / 134.0
		m = np.asarray(la.getchannel("A"), F)[..., None] / 255
		a = np.asarray(s.im, F)
		s.im = Image.fromarray(np.clip(a * (1 + (np.clip(k, .5, 1.2) - 1) * m * .7), 0, 255).astype(np.uint8))
		s.d = ImageDraw.Draw(s.im)

	def piece(s, t, x, y, size, fill, edge, ang=0.0, f="FreeSansBoldOblique"):
		"""Graffiti piece with fat outlines, highlight and drips."""
		def fn(d):
			cx, cy = s.p(x, y)
			fo = font(f, int(size / 3.8 * s.H))
			adv = 0
			for i, ch in enumerate(t):
				w = fo.getlength(ch) * .86
				oy = math.sin(i * 2.1 + ang) * size * 24
				o = (cx + adv, cy + oy)
				d.text((o[0] + 14, o[1] + 14), ch, font=fo, fill=(16, 14, 20, 255), stroke_width=22, stroke_fill=(16, 14, 20, 255), anchor="lm")
				d.text(o, ch, font=fo, fill=edge + (255,), stroke_width=20, stroke_fill=edge + (255,), anchor="lm")
				adv += w
			adv = 0
			for i, ch in enumerate(t):
				w = fo.getlength(ch) * .86
				oy = math.sin(i * 2.1 + ang) * size * 24
				o = (cx + adv, cy + oy)
				c2 = tuple(int(v * (.75 + .25 * (i % 2))) for v in fill)
				d.text(o, ch, font=fo, fill=c2 + (255,), stroke_width=9, stroke_fill=c2 + (255,), anchor="lm")
				d.text((o[0] - 5, o[1] - 7), ch, font=fo, fill=tuple(min(255, int(v * 1.25 + 50)) for v in fill) + (255,), anchor="lm")
				if s.r.random() < .6:
					dx = o[0] + w * s.r.uniform(.2, .8)
					d.line([(dx, o[1] + size * 60), (dx, o[1] + size * 60 + s.r.uniform(50, 190))], fill=edge + (230,), width=5)
				adv += w
		s.paint(fn)

	def tag(s, x, y, size, c, seed=0):
		"""One-line handwritten scrawl."""
		def fn(d):
			r = rng(s.seed + "tag%d" % seed)
			t = np.linspace(0, 1, 90)
			a, b = r.uniform(.4, 1, 5), r.uniform(0, 6.3, 5)
			X = t * size + sum(a[k] * .06 * size * np.sin((k + 2) * 5 * t + b[k]) for k in range(5))
			Y = sum(a[k] * .10 * size * np.sin((k + 2) * 7 * t + b[k] * 2) for k in range(5))
			d.line([s.p(x + X[k], y + Y[k]) for k in range(90)], fill=c + (240,), width=9, joint="curve")
			d.line([s.p(x, y - .25 * size), s.p(x + size, y - .2 * size)], fill=c + (240,), width=7)
		s.paint(fn)

	def finish(s, grime=.35):
		sz = (1024, 512)
		a = np.asarray(s.im.resize(sz, Image.LANCZOS), F) / 255
		em = np.asarray(s.em.resize(sz, Image.BOX), F) / 255
		h = np.asarray(s.hm.resize(sz, Image.BOX), F) / 255 * .30
		y, x = np.mgrid[0:512, 0:1024].astype(F)
		n1, n2 = noise(512, 1024, 2, 60, 1.1, s.seed + "n1"), noise(512, 1024, 4, 110, .9, s.seed + "n2", 1, .05)
		wall = np.clip(1 - em * 4, 0, 1)
		g = (sst(.0, 2.2, n2 + .5 * n1) * .8 + sst(400, 512, y) * .7) * grime
		a = mix(a, col(40, 36, 32), g * (.25 + .75 * wall))
		a = a * (1 + .05 * n1 * wall)[..., None]
		d = 6.0 / 1024
		a = shade(a, h, d, 3.8 / 512, .35, .30)
		gl = np.zeros((512, 1024), F)
		for x0, y0, x1, y1 in s.glass:
			X0, Y0 = x0 / 6 * 1024, (1 - y1 / 3.8) * 512
			X1, Y1 = x1 / 6 * 1024, (1 - y0 / 3.8) * 512
			q = ((x > X0) & (x < X1) & (y > Y0) & (y < Y1)).astype(F)
			gl = np.maximum(gl, q)
			edge = np.minimum(np.minimum(x - X0, X1 - x), np.minimum(y - Y0, Y1 - y))
			a = a * (1 - q * .35 * np.exp(-np.clip(edge, 0, 99) / 10))[..., None]
			em = em * (1 - q * .25 * np.exp(-np.clip(edge, 0, 99) / 10))
		r = np.where(gl > .5, .07, .55 + .05 * n1)
		h = np.where(gl > .5, .06, h + .0006 * n1)
		nx, ny = normal(np.clip(h, 0, 1).astype(F), d, 3.8 / 512, .7)
		nm = Image.fromarray(u8(np.dstack([nx * .5 + .5, ny * .5 + .5, r])))
		return u8(np.dstack([a, em])), np.asarray(nm.resize((512, 256), Image.BOX))


W_ = (238, 234, 224)
SB, SF = "LiberationSans-Bold", "LiberationSerif-Bold"


def s_chippy(s):
	s.frame((34, 84, 124), (232, 230, 220), (24, 70, 120), (220, 226, 226), .42)
	s.text("BATTERED & BRUISED", 1.3, 3.12, 5.5, 3.54, "Inter-Black", (255, 240, 200), 1, h=200)
	s.poly([(.5, 3.32), (.62, 3.44), (.86, 3.45), (1.0, 3.34), (1.14, 3.46), (1.12, 3.32), (1.14, 3.18), (1.0, 3.29), (.86, 3.19), (.62, 3.21)], (255, 170, 60), 1)
	s.oval(.64, 3.33, .69, 3.38, (20, 20, 30))

	def f(x0, y0, x1, y1):
		for k in range(int((x1 - x0) / .16) + 1):
			for j in range(5):
				s.rect(x0 + k * .16, y0 + .8 + j * .16, min(x0 + k * .16 + .15, x1), y0 + .95 + j * .16, (226, 236, 236) if (k + j) % 7 else (90, 170, 190), .75)
		s.counter(x0, x1, y0, .75, (196, 204, 206), .7)
		for k in range(4):
			s.rect(x0 + .2 + k * .8, y0 + .5, x0 + .85 + k * .8, y0 + .74, (255, 196, 80), 1)
			for j in range(5):
				s.oval(x0 + .22 + k * .8 + j * .12, y0 + .52, x0 + .36 + k * .8 + j * .12, y0 + .64, (204, 128, 40), .9)
		s.person(x0 + 1.2, y0 + .3, 1.55, (230, 232, 236), .6)
		for k in range(3):
			s.poster(x0 + .1 + k * 1.15, y1 - .62, 1.0, .5, ("COD 7.90|HADDOCK 8.20|SAUSAGE 3.10", "CHIPS 3.50|SCRAPS FREE|CURRY 1.60", "PIE 3.90|PEAS 1.40|PICKLED EGG 1")[k], (20, 30, 46), (255, 244, 190), .85)
	s.window(.32, 4.3, back=(196, 214, 216), e=.85, bars=(.5,), fill=f)
	s.star(3.9, 1.1, .3, "2 4 1")
	s.door(4.3, 5.68, (226, 228, 224))


def s_bookies(s):
	s.frame((22, 70, 44), (18, 54, 36), (16, 110, 60), (20, 58, 40), .6)
	s.text("BADBET", 1.2, 3.1, 4.2, 3.54, "Inter-BlackItalic", (255, 255, 255), 1, h=200)
	s.rect(4.35, 3.12, 5.55, 3.5, (250, 206, 30), .9)
	s.text("SINCE 1987", 4.42, 3.17, 5.48, 3.45, SB, (16, 80, 44), .8)

	def f(x0, y0, x1, y1):
		w = (x1 - x0) / 4
		for k in range(4):
			a = x0 + k * w + .05
			bg = ((226, 34, 44), (20, 96, 60), (24, 44, 120), (240, 190, 30))[k]
			s.rect(a, y0 + .1, a + w - .1, y1 - .1, bg, .75)
			s.rect(a + .05, y0 + 1.1, a + w - .15, y1 - .2, tuple(v * .5 for v in bg), .6)
			if k % 2 == 0:
				s.oval(a + .3, y0 + 1.25, a + w - .4, y0 + 1.85, (246, 246, 240), .85)
				for j in range(5):
					t = j * 1.256
					s.oval(a + w / 2 - .08 + .16 * math.cos(t), y0 + 1.51 + .18 * math.sin(t), a + w / 2 + .02 + .16 * math.cos(t), y0 + 1.6 + .18 * math.sin(t), (30, 30, 34), .5)
			else:
				s.poly([(a + .1, y0 + 1.2), (a + .3, y0 + 1.6), (a + .55, y0 + 1.75), (a + .75, y0 + 1.95), (a + .82, y0 + 1.7), (a + .7, y0 + 1.5), (a + .75, y0 + 1.2), (a + .62, y0 + 1.4), (a + .3, y0 + 1.42), (a + .22, y0 + 1.15)], (90, 56, 36), .6)
			s.text(("ACCA|7/1", "LAST|RACE", "BOTH TO|SCORE", "FREE|BET*")[k].split("|")[0], a + .05, y0 + .7, a + w - .15, y0 + 1.0, "Inter-Black", W_, .9)
			s.text(("ACCA|7/1", "LAST|RACE", "BOTH TO|SCORE", "FREE|BET*")[k].split("|")[1], a + .05, y0 + .25, a + w - .15, y0 + .62, "Inter-Black", (255, 230, 60), .9)
	s.window(.32, 4.3, .4, back=(60, 120, 90), fill=f)
	s.door(4.3, 5.68, (20, 60, 42), back=(120, 170, 140), sc=(90, 255, 120))


def s_kebab(s):
	s.frame((150, 30, 28), (238, 196, 60), (190, 24, 26), (150, 32, 30), .55)
	s.text("KEBAB ME UP", 1.0, 3.1, 4.4, 3.54, "Inter-Black", (255, 232, 70), 1, stroke=5, sc=(90, 8, 8), h=200)
	s.text("PIZZA BURGERS SHISH", 4.45, 3.2, 5.6, 3.4, SB, W_, .9)
	s.oval(.42, 3.08, .92, 3.56, (255, 200, 60), .9)
	s.poly([(.55, 3.45), (.79, 3.45), (.72, 3.16), (.62, 3.16)], (140, 62, 26), .5)

	def f(x0, y0, x1, y1):
		s.counter(x0, x1, y0, .8, (190, 196, 200), .75)
		s.rect(x0 + .1, y0 + .42, x1 - .1, y0 + .72, (150, 190, 150), .8)
		s.shelf(x0 + .12, x1 - .12, y0 + .44, "small", .3, .85, [(200, 40, 36), (90, 160, 60), (240, 220, 180), (230, 150, 50)], (150, 154, 158))
		for a in (x0 + .5, x0 + 1.15):     # doner spits, orange grill glow
			s.rect(a - .25, y0 + .82, a + .25, y0 + 1.75, (255, 116, 36), 1)
			s.poly([(a - .19, y0 + 1.65), (a + .19, y0 + 1.65), (a + .08, y0 + .9), (a - .08, y0 + .9)], (150, 78, 40), .7)
			for j in range(6):
				s.rect(a - .17 + j * .012, y0 + 1.58 - j * .11, a + .17 - j * .012, y0 + 1.6 - j * .11, (96, 46, 24), .5)
			s.rect(a - .01, y0 + .84, a + .01, y0 + 1.8, (200, 200, 200), .6)
		s.person(x0 + 2.0, y0 + .35, 1.5, (190, 36, 34), .5)
		for k in range(4):
			b = x0 + .1 + k * .92
			s.rect(b, y1 - .52, b + .85, y1 - .08, (250, 170, 40) if k % 2 else (30, 24, 24), .95)
			s.oval(b + .08, y1 - .46, b + .42, y1 - .14, (190, 110, 46), .8)
			s.oval(b + .13, y1 - .40, b + .37, y1 - .2, (120, 170, 60) if k % 2 else (220, 60, 40), .8)
			s.text(("LARGE", "MIXED", "CHIPS", "WRAP")[k], b + .46, y1 - .32, b + .82, y1 - .16, SB, W_, .9)
			s.text(("6.50", "8.00", "2.50", "5.00")[k], b + .46, y1 - .5, b + .82, y1 - .34, SB, (255, 240, 60), .9)
	s.window(.32, 4.3, back=(236, 200, 150), e=.9, bars=(.62,), fill=f)
	s.neon([(3.0, 1.95), (4.1, 1.95), (4.1, 2.18), (3.0, 2.18), (3.0, 1.95)], (60, 140, 255), 8)
	s.text("OPEN LATE", 3.05, 1.98, 4.05, 2.15, SB, (255, 60, 60), 1)
	s.door(4.3, 5.68, (196, 196, 194), back=(236, 200, 150), e=.85)


def s_offlicence(s):
	s.frame((40, 40, 46), (190, 40, 50), (120, 20, 60), (54, 52, 58), .55)
	s.text("LAST ORDERS", .5, 3.1, 3.4, 3.54, "Inter-Black", (255, 226, 90), 1, h=200)
	s.text("WINES BEERS SPIRITS", 3.55, 3.18, 5.5, 3.46, SB, W_, .95)

	def f(x0, y0, x1, y1):
		for j in range(6):
			s.shelf(x0 + .05, x1 - .05, y0 + .06 + j * .35, ("can", "bottle", "bottle", "bag", "bottle", "bottle")[j], .32, .8, [(30, 92, 44), (120, 72, 26), (60, 24, 30), (200, 160, 60), (190, 30, 40), (220, 224, 226), (24, 70, 130)])
		s.star(x0 + .6, y0 + 1.0, .27, "3 FOR 10")
		s.star(x1 - .5, y0 + 1.6, .24, "ICE!", (120, 220, 255), (10, 40, 110))
	s.window(.32, 4.3, .4, back=(226, 216, 190), bars=(.33, .66), fill=f)
	s.door(4.3, 5.68, (70, 70, 76), sc=(80, 255, 120))
	s.neon([(4.5, 2.03), (5.4, 2.03)], (255, 60, 170), 8)


def s_barber(s):
	s.frame((28, 32, 44), (200, 160, 90), (24, 26, 36), (40, 44, 58), .12)
	s.text("FADE TO GREY", .9, 3.1, 4.2, 3.54, "FreeSerifBoldItalic", (255, 210, 130), 1, h=200)
	s.text("TURKISH BARBER", 4.3, 3.2, 5.6, 3.42, SB, W_, .8)

	def f(x0, y0, x1, y1):
		for k in range(3):
			a = x0 + .2 + k * 1.2
			s.rect(a, y0 + .85, a + .8, y0 + 1.9, (255, 250, 236), 1)
			s.rect(a + .05, y0 + .9, a + .75, y0 + 1.85, (150, 176, 190), .7)
			s.poly([(a + .05, y0 + 1.3), (a + .5, y0 + 1.85), (a + .3, y0 + 1.85), (a + .05, y0 + 1.55)], (214, 230, 238), .85)
			s.shelf(a, a + .8, y0 + .75, "small", .2, .7)
			s.rect(a + .18, y0 + .32, a + .66, y0 + .52, (150, 30, 34), .55); s.rect(a + .18, y0 + .5, a + .32, y0 + 1.1, (170, 36, 40), .55); s.rect(a + .38, y0 + .02, a + .46, y0 + .32, (200, 200, 204), .5)
		s.person(x0 + 1.55, y0 + .1, 1.7, (30, 30, 34), .35)
	s.window(.32, 4.3, back=(210, 190, 156), bars=(.5,), fill=f)
	s.door(4.3, 5.4, (34, 38, 52))
	s.rect(5.4, .06, 5.68, 2.88, (28, 32, 44), 0, 120)
	for k in range(9):      # the pole
		c = ((230, 40, 44), W_, (40, 70, 190))[k % 3]
		s.poly([(5.47, 1.2 + k * .12), (5.61, 1.27 + k * .12), (5.61, 1.39 + k * .12), (5.47, 1.32 + k * .12)], c, 1)
	s.rect(5.45, 1.12, 5.63, 1.2, (210, 210, 214), 0, 200); s.rect(5.45, 2.36, 5.63, 2.46, (210, 210, 214), 0, 200)
	s.neon([(.6, 2.55), (1.2, 2.55), (1.5, 2.45), (1.2, 2.6)], (90, 220, 255), 7)


def s_charity(s):
	s.frame((110, 60, 130), (230, 226, 232), (122, 50, 146), (120, 70, 140), .4)
	s.text("Help the Weary", .7, 3.08, 3.9, 3.56, "Carlito-Bold", W_, 1, h=200)
	s.text("pre-loved, slightly stained", 3.95, 3.2, 5.6, 3.4, "Carlito-Bold", (255, 230, 120), .8)

	def f(x0, y0, x1, y1):
		for k in range(3):       # mannequins
			a = x0 + .45 + k * 1.3
			c = ((220, 90, 60), (60, 130, 140), (230, 200, 120))[k]
			s.rect(a - .02, y0, a + .02, y0 + .6, (90, 80, 70), .5)
			s.poly([(a - .3, y0 + .35), (a - .2, y0 + 1.0), (a - .27, y0 + 1.4), (a + .27, y0 + 1.4), (a + .2, y0 + 1.0), (a + .3, y0 + .35)], c, .75)
			s.rect(a - .2, y0 + .98, a + .2, y0 + 1.03, tuple(v * .5 for v in c), .6)
			s.oval(a - .1, y0 + 1.45, a + .1, y0 + 1.75, (226, 206, 186), .7)
		s.shelf(x0 + .75, x0 + 1.4, y0 + .3, "box", .22, .7); s.shelf(x0 + 2.05, x0 + 2.7, y0 + .3, "box", .22, .7)
		s.shelf(x0 + .75, x0 + 1.4, y0 + .75, "small", .3, .7); s.shelf(x0 + 2.05, x0 + 2.7, y0 + .75, "bottle", .24, .7)
		s.rect(x0 + .1, y1 - .22, x1 - .1, y1 - .2, (120, 120, 124), .5)
		for k in range(30):
			a = x0 + .15 + k * .12
			s.rect(a, y1 - .55 - .1 * (k % 3), a + .1, y1 - .2, s.r.uniform(60, 230, 3), .6)
	s.window(.32, 4.3, .42, back=(224, 214, 220), e=.65, bars=(.5,), fill=f)
	s.door(4.3, 5.68, (118, 64, 138), e=.55, sign="CLOSED", sc=(255, 180, 90))


def s_vape(s):
	s.frame((18, 18, 24), (60, 230, 200), (12, 12, 20), (26, 24, 36), .15)
	s.text("CLOUD NINE-ISH", .6, 3.1, 4.1, 3.54, "Inter-BlackItalic", (60, 255, 220), 1, h=200)
	s.text("VAPES", 4.25, 3.12, 5.55, 3.52, "Inter-Black", (255, 60, 200), 1)

	def f(x0, y0, x1, y1):
		for j in range(5):
			s.shelf(x0 + .1, x1 - .1, y0 + .12 + j * .36, "box" if j % 2 else "small", .3, .85, [(255, 60, 170), (60, 220, 255), (130, 255, 90), (255, 200, 40), (170, 90, 255), (255, 110, 50)], (40, 36, 60))
			s.rect(x0 + .1, y0 + .095 + j * .36, x1 - .1, y0 + .11 + j * .36, (200, 90, 255), 1)
		for k in range(6):
			a = x0 + 2.6 + .16 * math.cos(k * 1.05)
			s.oval(a - .28, y0 + 1.1 + .12 * math.sin(k * 1.05), a + .28, y0 + 1.5 + .12 * math.sin(k * 1.05), (226, 236, 250), .9)
		s.text("BLUE RAZZ", x0 + 2.2, y0 + 1.22, x0 + 3.02, y0 + 1.42, "Inter-Black", (60, 60, 220), .9)
	s.window(.32, 4.3, .4, back=(120, 80, 170), e=.9, fill=f)
	s.neon([(.42, .5), (.42, 2.78), (4.2, 2.78), (4.2, .5)], (255, 40, 200), 9)
	s.door(4.3, 5.68, (30, 28, 40), back=(140, 90, 190), e=.85, sc=(60, 255, 220))


def s_nails(s):
	s.frame((238, 170, 190), (250, 236, 238), (240, 90, 150), (244, 190, 206), .65)
	s.text("Nailed It", .8, 3.08, 3.3, 3.56, "FreeSerifBoldItalic", W_, 1, h=200)
	s.text("NAILS  BROWS  LASHES", 3.4, 3.2, 5.55, 3.42, SB, (110, 10, 60), .7)

	def f(x0, y0, x1, y1):
		for k in range(2):
			s.poster(x0 + .15 + k * 2.2, y0 + .75, 1.3, 1.15, "", ((250, 206, 216), (206, 180, 236))[k], W_, .85)
			for j in range(4):       # hand
				a = x0 + .45 + k * 2.2 + j * .17
				s.rect(a, y0 + .95, a + .12, y0 + 1.35 + .1 * math.sin(j * 1.1), (236, 184, 156), .8)
				s.oval(a, y0 + 1.27 + .1 * math.sin(j * 1.1), a + .12, y0 + 1.55 + .1 * math.sin(j * 1.1), (226, 20, 90), .95)
		s.shelf(x0 + 1.5, x0 + 2.3, y0 + .85, "small", .22, .85, [(240, 30, 90), (255, 130, 170), (150, 30, 110), (250, 90, 60), (100, 180, 220)], (250, 250, 250))
		s.shelf(x0 + 1.5, x0 + 2.3, y0 + 1.2, "small", .22, .85, [(240, 30, 90), (255, 130, 170), (150, 30, 110), (250, 210, 60), (100, 180, 220)], (250, 250, 250))
		s.counter(x0 + .1, x1 - .1, y0, .55, (250, 226, 232), .7)
	s.window(.32, 4.3, back=(250, 222, 230), e=.85, bars=(.5,), fill=f)
	s.neon([(4.55, 2.02), (4.7, 2.14), (4.85, 2.02), (5.0, 2.14), (5.15, 2.02), (5.3, 2.14)], (255, 70, 160), 7)
	s.door(4.3, 5.68, (246, 240, 240), back=(250, 220, 230), sc=(255, 60, 150))


def s_cafe(s):
	s.frame((70, 40, 30), (222, 200, 150), (238, 220, 170), (88, 48, 36), .35)
	s.text("GREASY MO'S CAFE", 1.0, 3.12, 5.0, 3.52, "Caladea-Bold", (120, 30, 24), .1, h=200)

	def f(x0, y0, x1, y1):
		for k in range(2):
			s.pendant(x0 + .9 + k * 1.9, y1, y1 - .6)
		s.counter(x0 + 1.5, x1, y0 + .3, .65, (150, 60, 46), .6)
		s.shelf(x0 + 1.6, x1 - .1, y0 + 1.0, "bottle", .24, .7, [(200, 30, 30), (90, 50, 26), (240, 200, 60)])
		for a in (x0 + .15, x0 + 1.9):
			s.rect(a, y0 + .42, a + .95, y0 + .48, (232, 226, 214), .75); s.rect(a + .44, y0, a + .5, y0 + .42, (90, 88, 86), .4)
			for j in range(3):
				s.rect(a + .15 + j * .25, y0 + .48, a + .2 + j * .25, y0 + .62, ((210, 30, 30), (110, 56, 26), W_)[j], .8)
		s.person(x0 + .95, y0, 1.25, (60, 70, 110), .4)
		s.poster(x0 + .15, y0 + 1.05, 1.15, .9, "ALL DAY|BREAKFAST|4.99", (30, 44, 34), (255, 246, 214), .7)
		s.poster(x1 - .75, y0 + 1.35, .65, .6, "TEA|80p", (226, 60, 40), W_, .7)
	s.window(.32, 4.3, back=(240, 206, 140), e=.8, bars=(.33, .66), fc=(86, 48, 36), fill=f)
	s.door(4.3, 5.68, (92, 50, 38), back=(240, 206, 140))


def s_estate(s):
	s.frame((236, 236, 234), (30, 60, 90), (18, 46, 78), (222, 222, 220), .3)
	s.text("GRABBIT & RUNN", .6, 3.12, 3.9, 3.52, SF, W_, 1, h=200)
	s.text("SALES . LETTINGS . EXCUSES", 4.0, 3.23, 5.6, 3.38, SB, (120, 200, 255), .8)

	def f(x0, y0, x1, y1):
		r = s.r
		for i in range(6):
			for j in range(3):
				a, b = x0 + .13 + i * .62, y0 + .16 + j * .68
				s.rect(a - .02, b - .02, a + .54, b + .58, (255, 255, 250), 1)
				sky = (120, 170, 220)
				s.rect(a + .03, b + .2, a + .49, b + .53, sky, .85)
				c = r.uniform(90, 220, 3)
				s.rect(a + .1, b + .2, a + .42, b + .38, c, .8)
				s.poly([(a + .06, b + .38), (a + .46, b + .38), (a + .26, b + .5)], c * .5, .7)
				s.rect(a + .22, b + .2, a + .29, b + .31, (60, 40, 36), .6)
				s.rect(a + .03, b + .2, a + .49, b + .225, (70, 120, 50), .8)
				s.text("%d,000" % r.integers(190, 980), a + .03, b + .08, a + .4, b + .17, SB, (18, 46, 78), .8)
				s.rect(a + .03, b + .03, a + .45, b + .045, (140, 140, 144), .8)
	s.window(.32, 4.3, back=(220, 226, 232), e=.7, fill=f)
	s.door(4.3, 5.68, (24, 52, 84), back=(214, 220, 226), sign="CLOSED")


def s_pawn(s):
	s.frame((30, 30, 32), (230, 190, 50), (240, 196, 30), (44, 44, 46), .75)
	s.text("CA$H 4 OWT", .9, 3.1, 3.9, 3.54, "Inter-Black", (190, 20, 24), .35, h=200)
	s.text("GOLD . PHONES . REGRETS", 4.0, 3.2, 5.6, 3.4, SB, (30, 26, 20), .1)
	for k in range(3):
		s.oval(.42 + k * .15, 3.32 - (k == 1) * .14, .58 + k * .15, 3.48 - (k == 1) * .14, (170, 110, 10), .5)

	def f(x0, y0, x1, y1):
		for j in range(3):
			y = y0 + .12 + j * .66
			s.rect(x0 + .05, y - .04, x1 - .05, y, (90, 90, 96), .6)
			x = x0 + .12
			while x < x1 - .5:
				k = s.r.integers(5)
				if k == 0:       # TV
					s.rect(x, y, x + .62, y + .42, (16, 16, 18), .4); s.rect(x + .03, y + .04, x + .59, y + .39, s.r.uniform(60, 240, 3), .95); x += .7
				elif k == 1:     # guitar
					s.oval(x, y, x + .24, y + .26, (190, 90, 30), .75); s.oval(x + .03, y + .2, x + .21, y + .38, (190, 90, 30), .75); s.rect(x + .1, y + .3, x + .14, y + .6, (60, 40, 30), .6); x += .32
				elif k == 2:     # rings
					for q in range(5):
						s.oval(x + q * .08, y + .02, x + q * .08 + .06, y + .09, (255, 214, 70), 1)
					s.rect(x, y, x + .42, y + .02, (40, 20, 60), .6); x += .5
				elif k == 3:     # console
					s.rect(x, y, x + .4, y + .1, (30, 30, 36), .5); s.rect(x + .05, y + .1, x + .2, y + .3, s.r.uniform(60, 240, 3), .8); s.rect(x + .22, y + .1, x + .36, y + .3, s.r.uniform(60, 240, 3), .8); x += .48
				else:            # watch / clock
					s.oval(x, y + .02, x + .26, y + .28, (230, 200, 110), .8); s.oval(x + .03, y + .05, x + .23, y + .25, W_, .9); s.rect(x + .125, y + .15, x + .14, y + .24, (20, 20, 20), .5); x += .34
		s.star(x1 - .5, y0 + 1.6, .28, "WE BUY", (255, 60, 40), W_)
	s.window(.32, 4.3, back=(226, 214, 190), e=.75, bars=(.5,), fill=f)
	for k in range(27):      # security grille
		x = .42 + k * .145
		s.rect(x, .57, x + .012, 2.82, (120, 120, 124), 0)
	s.door(4.3, 5.68, (52, 52, 56), sc=(255, 220, 60))


def s_laundrette(s):
	s.frame((70, 150, 170), (236, 236, 230), (240, 240, 232), (96, 168, 184), .6)
	s.text("SOAP OPERA", .7, 3.1, 3.4, 3.54, "Inter-ExtraBold", (20, 90, 150), .3, h=200)
	s.text("LAUNDRETTE", 3.5, 3.16, 5.5, 3.46, SB, (220, 60, 70), .4)

	def f(x0, y0, x1, y1):
		for j in range(2):
			for k in range(6):
				a, b = x0 + .06 + k * .63, y0 + .04 + j * .74
				s.rect(a, b, a + .59, b + .7, (222, 226, 224), .85)
				s.rect(a + .03, b + .56, a + .56, b + .67, (60, 120, 170), .8)
				s.oval(a + .4, b + .58, a + .48, b + .65, (255, 80, 60), 1)
				s.oval(a + .08, b + .05, a + .51, b + .52, (150, 156, 160), .7)
				c = s.r.uniform(40, 200, 3)
				s.oval(a + .13, b + .1, a + .46, b + .47, (24, 34, 48), .5)
				s.oval(a + .15, b + .1, a + .42, b + .3, c, .6); s.oval(a + .22, b + .2, a + .44, b + .36, 255 - c, .55)
		s.poster(x0 + .2, y0 + 1.62, 1.6, .5, "SERVICE WASH 9.00|NO DYEING. NO CRYING.", (255, 250, 240), (30, 70, 140), .85)
		s.poster(x0 + 2.3, y0 + 1.62, 1.2, .5, "LAST WASH|2 AM", (255, 226, 60), (30, 30, 40), .85)
	s.window(.32, 4.3, .36, back=(206, 230, 232), e=.95, bars=(.5,), fill=f)
	s.door(4.3, 5.68, (230, 232, 228), back=(206, 230, 232), e=.9, sign="24 HRS", sc=(90, 200, 255))


def s_supermarket(s):
	s.frame((236, 236, 234), (230, 90, 20), (236, 96, 20), (210, 212, 210), .85)
	s.text("PRICEFIGHTER", .6, 3.12, 4.2, 3.52, "Inter-ExtraBold", W_, 1, h=200)
	s.text("express", 4.3, 3.08, 5.55, 3.5, "Inter-SemiBoldItalic", (255, 230, 90), 1)

	def f(x0, y0, x1, y1):
		for j in range(4):
			s.shelf(x0 + .05, x1 - .05, y0 + .08 + j * .37, ("box", "bag", "can", "box")[j], .33, .9, board=(200, 200, 204))
		s.rect(x0 + .1, y0 + 1.55, x1 - .1, y0 + 1.9, (230, 60, 30), .95)
		s.text("MEAL DEAL 3.50", x0 + .2, y0 + 1.58, x1 - .2, y0 + 1.87, "Inter-Black", (255, 240, 60), 1)
		s.person(x0 + 1.5, y0, 1.45, (40, 50, 90), .45)
	s.window(.32, 3.5, .3, back=(236, 240, 240), e=1, bars=(.5,), fc=(90, 92, 96), fill=f)
	s.rect(3.5, .06, 5.68, 2.88, (80, 82, 86), 0, 120)      # sliding doors
	for x0 in (3.58, 4.62):
		g = (x0, .1, x0 + .98, 2.4)
		s.interior(*g, (236, 240, 240), 1)
		for j in range(4):
			s.shelf(x0 + .1, x0 + .88, .6 + j * .35, "box", .3, .85, board=(200, 200, 204))
		s.rect(x0, 1.15, x0 + .98, 1.24, (240, 110, 30), .7)
		s.mask(g, 60); s.glass.append(g)
	s.rect(3.58, 2.46, 5.6, 2.82, (20, 130, 70), .9)
	s.text("OPEN 24 HOURS", 3.7, 2.52, 5.5, 2.76, SB, W_, 1)


def closed(s, k):
	sch = [((112, 104, 90), (170, 160, 140), (70, 60, 52), "MANNY'S CARPETS", (190, 176, 150)), ((52, 72, 66), (110, 120, 110), (140, 132, 112), "TANFASTIC", (90, 60, 50)), ((90, 44, 40), (150, 130, 110), (36, 34, 36), "FONES 4 LESS", (180, 180, 184))][k]
	s.frame(sch[0], sch[1], sch[2], sch[0], 0)
	s.text(sch[3], 1.0, 3.12, 5.0, 3.5, ("Caladea-Bold", "FreeSerifBoldItalic", "Inter-Black")[k], sch[4], 0, h=185)
	if k == 0:
		s.shutter(.32, 5.68)
		s.piece("WOBBLE", .75, 1.55, 1.25, (255, 90, 170), (30, 40, 150))
		s.tag(4.4, .7, .9, (20, 20, 24), 1); s.tag(.5, .5, .7, (230, 230, 230), 2)
	elif k == 1:
		s.shutter(.32, 4.3, (124, 120, 112)); s.shutter(4.36, 5.68, (110, 116, 124))
		s.piece("SKRT", .75, 1.6, 1.45, (120, 230, 90), (120, 30, 150), 1.0)
		s.tag(4.55, 1.7, .9, (220, 40, 40), 3); s.tag(4.5, .8, .8, (240, 240, 240), 4); s.tag(3.3, .5, .7, (20, 20, 26), 5)
	else:       # boarded up and fly-posted
		s.shutter(.32, 5.68, (96, 100, 106))
		for j in range(9):
			a, b = .5 + (j % 5) * .72, 1.45 - (j // 5) * 1.05
			bg = ((250, 220, 40), (230, 40, 90), (240, 240, 234), (40, 200, 190), (30, 30, 34))[j * 3 % 5]
			s.rect(a, b, a + .68, b + 1.0, bg, 0, 118)
			fg = (24, 22, 26) if sum(bg) > 380 else (250, 240, 90)
			for q, t in enumerate((("RAVE", "TIL", "DAWN"), ("LOST", "CAT", "AGAIN"), ("DJ", "GARY", "LIVE"))[j % 3]):
				s.text(t, a + .05, b + .68 - q * .27, a + .63, b + .92 - q * .27, "Inter-Black", fg)
			s.rect(a + .06, b + .05, a + .62, b + .1, fg)
		s.piece("YO", 4.2, 1.5, .95, (255, 160, 30), (190, 20, 30), 2.0)
		s.tag(.6, .62, 1.1, (90, 220, 250), 6); s.tag(3.0, 2.6, 1.0, (250, 250, 250), 7)


def s_shut1(s): closed(s, 0)
def s_shut2(s): closed(s, 1)
def s_shut3(s): closed(s, 2)


def s_pub(s):
	s.frame((20, 44, 36), (196, 156, 70), (16, 36, 30), (28, 56, 46), .10)
	s.text("The Legless Arms", 1.0, 3.08, 5.0, 3.56, "FreeSerifBold", (255, 212, 110), .9, h=200)

	def f(x0, y0, x1, y1):
		s.shelf(x0 + .1, x1 - .1, y0 + 1.1, "bottle", .3, .8, [(160, 90, 30), (90, 40, 20), (60, 110, 50), (210, 160, 60)])
		s.shelf(x0 + .1, x1 - .1, y0 + .7, "bottle", .3, .7, [(160, 90, 30), (90, 40, 20), (60, 110, 50), (210, 160, 60)])
		s.person(x0 + .45, y0 - .05, 1.5, (90, 40, 40), .3); s.person(x1 - .4, y0 - .05, 1.45, (40, 50, 80), .3)
		s.pendant((x0 + x1) / 2, y1, y1 - .35)
		lead = (60, 50, 36)      # leaded lights in the top part, some stained glass
		for k in range(int((x1 - x0) / .2) + 1):
			for j in range(2):
				if (k + j) % 3 == 0:
					a = x0 + k * .2
					s.rect(a, y1 - .42 + j * .21, min(a + .2, x1), y1 - .21 + j * .21, ((190, 40, 40), (230, 170, 40), (40, 130, 80))[(k + j) // 3 % 3], .85)
			s.rect(x0 + k * .2 - .008, y1 - .42, x0 + k * .2 + .008, y1, lead, 0)
		for y in (y1 - .42, y1 - .21):
			s.rect(x0, y - .01, x1, y + .01, lead, 0)
	s.window(.32, 2.25, .8, back=(224, 150, 72), e=.75, bars=(.5,), fc=(28, 60, 48), fill=f)
	s.door(2.25, 3.75, (30, 62, 50), back=(230, 160, 80), glass=False, sign="", e=.7)
	s.rect(2.99, .08, 3.01, 2.28, (10, 20, 16), 0, 60)
	s.window(3.75, 5.68, .8, back=(224, 150, 72), e=.75, bars=(.5,), fc=(28, 60, 48), fill=f)
	for x in (2.3, 3.7):      # carriage lamps
		s.rect(x - .06, 2.35, x + .06, 2.62, (255, 214, 130), 1, 190); s.rect(x - .08, 2.62, x + .08, 2.68, (20, 20, 20), 0, 200); s.rect(x - .08, 2.30, x + .08, 2.35, (20, 20, 20), 0, 200)


def s_pizza(s):
	s.frame((40, 90, 50), (240, 240, 230), (24, 110, 56), (200, 40, 36), .6)
	s.text("SLICE OF NIGHT", .6, 3.1, 4.3, 3.54, "Inter-Black", W_, 1, stroke=4, sc=(200, 30, 30), h=200)
	s.poly([(4.7, 3.52), (5.4, 3.46), (4.95, 3.1)], (250, 196, 70), 1)
	for a, b in ((4.88, 3.42), (5.12, 3.4), (4.97, 3.26)):
		s.oval(a, b - .05, a + .1, b + .04, (200, 40, 30), .9)

	def f(x0, y0, x1, y1):
		s.counter(x0, x1, y0, .7, (200, 44, 38), .75)
		s.rect(x0 + .3, y0 + .78, x0 + 1.5, y0 + 1.35, (120, 124, 128), .6); s.rect(x0 + .4, y0 + .86, x0 + 1.4, y0 + 1.1, (255, 120, 30), 1)
		for k in range(3):
			a = x0 + 1.9 + k * .55
			s.rect(a, y0 + .7, a + .5, y0 + .76 + .06 * (3 - k) * 2, (216, 190, 150), .75)
		s.person(x0 + 1.75, y0 + .3, 1.5, (240, 240, 240), .6)
		for k in range(4):
			b = x0 + .1 + k * .93
			s.rect(b, y1 - .55, b + .86, y1 - .08, (28, 26, 28), .8)
			s.oval(b + .05, y1 - .5, b + .43, y1 - .13, (236, 180, 70), .95); s.oval(b + .1, y1 - .44, b + .38, y1 - .19, (214, 70, 40), .95)
			s.text(("9in", "12in", "HOT", "BBQ")[k], b + .46, y1 - .3, b + .82, y1 - .14, SB, W_, .9); s.text(("5.99", "8.99", "9.49", "9.99")[k], b + .46, y1 - .5, b + .82, y1 - .34, SB, (120, 255, 120), .9)
	s.window(.32, 4.3, back=(244, 224, 180), e=.95, bars=(.5,), fill=f)
	s.door(4.3, 5.68, (220, 220, 214), back=(244, 224, 180), e=.9)


def s_tattoo(s):
	s.frame((22, 20, 22), (90, 20, 26), (16, 14, 16), (30, 26, 30), .05)
	s.text("REGRETS", .6, 3.08, 3.3, 3.56, "FreeSerifBoldItalic", (255, 50, 60), 1, h=200)
	s.text("TATTOO & PIERCING", 3.45, 3.2, 5.55, 3.42, SF, (240, 230, 210), .7)

	def f(x0, y0, x1, y1):
		for i in range(7):
			for j in range(3):
				a, b = x0 + .1 + i * .54, y0 + .15 + j * .66
				s.rect(a, b, a + .44, b + .56, (236, 226, 204), .65)
				c = ((170, 24, 30), (24, 60, 110), (30, 30, 34), (30, 100, 60))[(i + j * 2) % 4]
				k = (i * 2 + j) % 4
				if k == 0:
					s.oval(a + .08, b + .2, a + .24, b + .42, c, .6); s.oval(a + .2, b + .2, a + .36, b + .42, c, .6); s.poly([(a + .09, b + .29), (a + .35, b + .29), (a + .22, b + .1)], c, .6)
				elif k == 1:
					s.rect(a + .2, b + .08, a + .24, b + .46, c, .6); s.rect(a + .1, b + .38, a + .34, b + .42, c, .6); s.poly([(a + .06, b + .2), (a + .22, b + .06), (a + .38, b + .2), (a + .22, b + .13)], c, .6)
				elif k == 2:
					s.oval(a + .1, b + .2, a + .34, b + .46, c, .6); s.rect(a + .16, b + .1, a + .28, b + .22, c, .6); s.oval(a + .14, b + .28, a + .2, b + .35, (236, 226, 204), .65); s.oval(a + .24, b + .28, a + .3, b + .35, (236, 226, 204), .65)
				else:
					s.poly([(a + .22, b + .5), (a + .27, b + .33), (a + .4, b + .33), (a + .3, b + .22), (a + .34, b + .07), (a + .22, b + .17), (a + .1, b + .07), (a + .14, b + .22), (a + .04, b + .33), (a + .17, b + .33)], c, .6)
	s.window(.32, 4.3, back=(110, 40, 44), e=.7, fill=f)
	s.neon([(1.2, 1.0), (1.6, 1.9), (2.0, 1.3), (2.4, 1.9), (2.8, 1.0), (2.0, .75), (1.2, 1.0)], (255, 40, 60), 11)
	s.door(4.3, 5.68, (36, 30, 34), back=(120, 40, 44), sc=(255, 60, 60))


def s_phones(s):
	s.frame((236, 236, 240), (40, 110, 230), (30, 90, 220), (210, 214, 222), .7)
	s.text("CRACKED IT", .7, 3.1, 3.4, 3.54, "Inter-Black", W_, 1, h=200)
	s.text("PHONE REPAIR . UNLOCKING", 3.5, 3.2, 5.6, 3.4, SB, (255, 240, 80), .9)

	def f(x0, y0, x1, y1):
		for i in range(12):
			for j in range(4):
				a, b = x0 + .1 + i * .315, y0 + .15 + j * .46
				s.rect(a, b, a + .19, b + .36, (20, 20, 24), .4)
				c = s.r.uniform(40, 255, 3)
				s.rect(a + .012, b + .03, a + .178, b + .33, c, 1); s.rect(a + .03, b + .1, a + .16, b + .16, 255 - c, 1)
				s.rect(a, b - .05, a + .19, b - .015, (255, 236, 60), .8)
		s.star(x1 - .5, y0 + .5, .28, "FIXED!*", (255, 50, 60), W_)
	s.window(.32, 4.3, back=(226, 234, 246), e=.95, bars=(.5,), fill=f)
	s.door(4.3, 5.68, (226, 228, 234), back=(226, 234, 246), sc=(80, 160, 255))


SHOPS = ["chippy", "bookies", "kebab", "offlicence", "barber", "charity", "vape", "nails", "cafe", "estate",
	"pawn", "laundrette", "supermarket", "shut1", "shut2", "shut3", "pub", "pizza", "tattoo", "phones"]


def one_shop(i):
	s = Shop("shop_" + SHOPS[i])
	globals()["s_" + SHOPS[i]](s)
	return (i, *s.finish(.45 if "shut" in SHOPS[i] else .22))


# ------------------------------------------------------------------ run

GROUND = ["asphalt", "asphalt_worn", "paving", "setts", "concrete", "grass", "dirt", "sand", "gravel", "rock"]
WALLS = ["brick_red", "brick_yellow", "brick_dark", "stone", "render", "concrete_wall", "corrugated", "wood", "roof_tile", "roof_slate", "roof_flat", "bark", "hedge"]
CARDS = ["leaves", "pine", "palm", "ivy"]


def job(t):
	kind, arg = t
	if kind == "f":
		return kind, one_facade(arg)
	if kind == "s":
		return kind, one_shop(arg)
	if kind == "r":
		return kind, one_room(arg)
	globals()[kind + "_" + arg]()
	return kind, arg


def main():
	os.makedirs(OUT, exist_ok=True)
	want = sys.argv[1:]
	jobs = [("g", n) for n in GROUND] + [("w", n) for n in WALLS] + [("c", n) for n in CARDS] + [("x", n) for n in ("decals", "water", "macro")]
	jobs = [j for j in jobs if not want or j[1] in want]
	if not want or "facades" in want:
		jobs += [("f", i) for i in range(16 + len(DOORS))]
	if not want or "shops" in want:
		jobs += [("s", i) for i in range(len(SHOPS))]
	if not want or "rooms" in want:
		jobs += [("r", i) for i in range(16)]
	got = {"f": [], "s": [], "r": []}
	with Pool(min(8, os.cpu_count() or 4)) as p:
		for k, r in p.imap_unordered(job, jobs):
			if k in got:
				got[k].append(r)
	if got["f"]:
		atlas(got["f"], 4, 6, "facades_a.webp", "facades_n.jpg", 80)
	if got["s"]:
		atlas(got["s"], 4, 5, "shops_a.webp", "shops_n.jpg", 80)
	if got["r"]:
		im = Image.new("RGB", (1024, 1024))
		for i, a in got["r"]:
			im.paste(Image.fromarray(a), (i % 4 * 256, i // 4 * 256))
		write(im, "rooms.webp", 90, (4, 4))
	size = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
	print("%d textures, %.1f MB" % (len([f for f in os.listdir(OUT) if not f.endswith(".import")]), size / 1e6))


if __name__ == "__main__":
	main()
