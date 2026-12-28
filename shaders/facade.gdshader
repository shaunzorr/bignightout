shader_type spatial;
// UV = metres on the wall. COLOR = wall tint. UV2.x = building seed, UV2.y = style (0 office, 1 brick flats, 2 house, 3 shed, 4 plain) + 10 if shop at ground.
global uniform float night;

float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

float rect(vec2 f, vec2 lo, vec2 hi, vec2 w) {
	vec2 a = smoothstep(lo - w, lo + w, f) * (1.0 - smoothstep(hi - w, hi + w, f));
	return a.x * a.y;
}

void fragment() {
	float sd = floor(UV2.x + 0.5);
	float st = floor(UV2.y + 0.5);
	float shop = step(9.5, st);
	st -= shop * 10.0;
	vec2 uv = UV;
	vec3 wall = COLOR.rgb;
	vec2 cell = vec2(3.0, 3.5);
	vec2 lo = vec2(0.06, 0.1), hi = vec2(0.94, 0.86);
	float lit_p = 0.26;
	if (st > 0.5) { cell = vec2(2.9, 3.0); lo = vec2(0.28, 0.3); hi = vec2(0.72, 0.82); lit_p = 0.3; }
	if (st > 1.5) { cell = vec2(3.3, 2.8); lo = vec2(0.25, 0.32); hi = vec2(0.75, 0.8); lit_p = 0.28; }
	if (st > 2.5) { cell = vec2(5.0, 7.0); lo = vec2(0.1, 0.72); hi = vec2(0.9, 0.86); lit_p = 0.2; }
	vec2 g = uv / cell;
	vec2 fw = fwidth(g);
	vec2 id = floor(g);
	vec2 f = fract(g);
	float detail = 1.0 - smoothstep(0.25, 0.9, max(fw.x, fw.y));
	float win = rect(f, lo, hi, fw * 0.7) * (st > 3.5 ? 0.0 : 1.0);
	// Brick or panel lines.
	float bd = 1.0 - smoothstep(0.02, 0.12, fwidth(uv.y));
	if (st > 0.5 && st < 2.5 && bd > 0.0) {
		vec2 b = uv * vec2(4.4, 13.0);
		b.x += 0.5 * mod(floor(b.y), 2.0);
		vec2 bf = fract(b);
		float m = step(0.06, bf.x) * step(0.14, bf.y);
		wall *= mix(1.0, mix(0.62, 0.88 + 0.24 * h21(floor(b)), m), bd);
	} else if (st > 2.5 && st < 3.5) {
		wall *= mix(1.0, 0.8 + 0.2 * sin(uv.x * 25.0), bd);
	}
	wall *= 0.85 + 0.15 * smoothstep(0.0, 6.0, uv.y);
	float r = h21(id + sd * 1.37);
	float floor_on = st < 0.5 ? step(0.7, h21(vec2(id.y, sd))) * 0.4 : 0.0;
	float lit = step(1.0 - lit_p - floor_on, r);
	vec3 warm = mix(vec3(1.0, 0.72, 0.38), vec3(1.0, 0.86, 0.62), h21(id * 3.1 + sd));
	if (st < 0.5) warm = mix(vec3(0.85, 0.92, 1.0), vec3(1.0, 0.85, 0.6), step(0.55, h21(vec2(sd, 3.0))));
	if (h21(id + 7.7 + sd) > 0.95) warm = vec3(0.35, 0.5, 1.0) * (0.75 + 0.25 * sin(TIME * 7.0 + r * 40.0));
	if (h21(id + 2.2 + sd) > 0.985) warm = vec3(1.0, 0.2, 0.6);
	// Fake interior: brighter at the ceiling, curtains, furniture silhouette.
	vec2 q = (f - lo) / (hi - lo);
	float inner = 0.45 + 0.65 * q.y;
	float curtain = st > 0.5 ? smoothstep(0.24, 0.2, min(q.x, 1.0 - q.x)) * step(0.45, h21(id + 9.0)) : 0.0;
	inner *= 1.0 - 0.55 * curtain;
	inner *= 1.0 - 0.6 * step(q.y, 0.16 + 0.3 * h21(vec2(floor(q.x * 4.0), id.x + id.y + sd))) * step(0.5, h21(id + 5.0));
	float bar = 1.0 - (st > 0.5 ? smoothstep(0.03, 0.02, abs(q.x - 0.5)) * 0.8 : 0.0);
	vec3 em = warm * lit * inner * bar * win * 0.8;
	vec3 alb = mix(wall, vec3(0.02, 0.025, 0.035), win);
	// Shop front.
	if (shop > 0.5) {
		float sh = 1.0 - smoothstep(3.55, 3.6, uv.y);
		vec2 sg = vec2(uv.x / 6.0, uv.y / 3.6);
		vec2 sf = fract(sg);
		float sid = floor(sg.x) + sd * 3.0;
		float open = step(0.55, h21(vec2(sid, 1.0)));
		float glass = rect(sf, vec2(0.05, 0.14), vec2(0.95, 0.76), fwidth(sg)) * sh;
		float fascia = rect(sf, vec2(0.03, 0.8), vec2(0.97, 0.98), fwidth(sg)) * sh;
		vec3 hue = 0.55 + 0.45 * cos(6.283 * (h21(vec2(sid, 2.0)) + vec3(0.0, 0.33, 0.67)));
		vec3 shut = vec3(0.12) * (0.7 + 0.3 * sin(uv.y * 60.0));
		alb = mix(alb, mix(shut, vec3(0.03), open), glass);
		alb = mix(alb, hue * 0.35, fascia);
		alb = mix(alb, vec3(0.05), sh * (1.0 - glass) * (1.0 - fascia));
		float shelf = 0.6 + 0.4 * step(0.35, fract(sf.y * 6.0));
		shelf *= 0.7 + 0.5 * h21(floor(vec2(uv.x * 3.0, uv.y * 3.0)) + sid);
		em = mix(em, mix(vec3(1.0, 0.93, 0.8), hue, 0.25) * open * shelf * 0.75, glass);
		em = mix(em, hue * (0.25 + 0.75 * open) * 0.6, fascia);
		win = max(win * (1.0 - sh), glass * open);
	}
	ALBEDO = alb;
	ROUGHNESS = mix(0.88, 0.08, win * detail);
	SPECULAR = mix(0.3, 0.7, win);
	EMISSION = em * mix(0.15, 1.0, night);
}
