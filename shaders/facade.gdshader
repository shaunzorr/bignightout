shader_type spatial;
// Building wall. UV = (bays, floors; 0..1 = ground floor). COLOR = tint. UV2 = (building seed, style 0..15, see Mats.FACADES).
#include "res://shaders/surf.gdshaderinc"
uniform sampler2DArray tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;      // alpha: 0 wall, 0.1 trim, 1 glass
uniform sampler2DArray tex_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray rooms : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
uniform vec4 win[16];         // window in the bay: x0, y0, x1, y1 (0..1)
uniform vec4 info[16];        // bay width, floor height, kind (0 home, 1 office, 2 mirror office, 3 no window), door layer (-1 none)
uniform float energy = 1.6;

vec3 light_colour(vec3 h, float office) {
	vec3 home = h.y < 0.45 ? vec3(1.0, 0.63, 0.30) : (h.y < 0.80 ? vec3(1.0, 0.76, 0.48) : vec3(0.92, 0.94, 1.0));
	if (h.z > 0.975) home = vec3(1.0, 0.15, 0.55);
	else if (h.z > 0.955) home = vec3(0.35, 0.35, 1.0);
	return mix(home, h.y < 0.7 ? vec3(0.86, 0.95, 1.0) : vec3(1.0, 0.86, 0.62), office);
}

float chance(vec2 id, float seed, float office) {
	return office > 0.5 ? 0.14 + 0.62 * step(0.68, h21(vec2(id.y * 1.3 + 0.5, seed))) : 0.42;
}

// Average light of a block of windows, for far away. level 0 = one window.
vec3 far_light(vec2 uv, float level, float seed, float office) {
	float k = exp2(level);
	vec2 id = floor(uv / k);
	vec3 h = h23(id + vec2(seed * 1.37, seed * 0.71) + level * 31.0);
	float p = chance(floor(uv), seed, office);
	float lit = mix(step(1.0 - p, h.x), clamp(p + (h.x - 0.5) * 0.9 / k, 0.0, 1.0), step(0.5, level));
	return mix(light_colour(h, office), vec3(1.0, 0.76, 0.5), clamp(level * 0.4, 0.0, 1.0)) * lit;
}

void fragment() {
	int st = clamp(int(UV2.y + 0.5), 0, 15);
	float seed = floor(UV2.x + 0.5);
	vec2 bay = info[st].xy;
	float kind = info[st].z;
	float office = step(0.5, kind) * step(kind, 2.5);
	vec2 id = floor(UV), f = fract(UV);
	vec2 fw = fwidth(UV);
	float fm = max(fw.x, fw.y);
	float layer = float(st);
	float door = 0.0;
	if (id.y < 0.5 && info[st].w > 0.0) {      // front doors: every second or third bay of the ground floor
		door = step(mod(id.x + floor(seed), st == 0 || st == 5 || st > 11 ? 3.0 : 2.0), 0.5);
		layer = mix(layer, info[st].w, door);
	}
	vec4 a = texture(tex_a, vec3(UV.x, -UV.y, layer));
	vec3 nt = texture(tex_n, vec3(UV.x, -UV.y, layer)).xyz;
	vec2 wall = UV * bay;
	vec4 m = texture(macro, wall * 0.041 + seed * 0.137);
	float glass = clamp((a.a - 0.1) / 0.9, 0.0, 1.0);
	float paint = mix(1.0 - smoothstep(0.02, 0.08, a.a), 1.0 - glass, smoothstep(0.06, 0.3, fm));      // what the tint colours
	vec3 tint = st == 4 || st == 5 ? COLOR.rgb * COLOR.rgb * COLOR.rgb : COLOR.rgb;      // pastel stucco: make the paint count at night
	vec3 c = a.rgb * mix(vec3(1.0), tint, paint);
	c *= 0.72 + 0.56 * m.g;
	c *= 1.0 - 0.35 * smoothstep(0.35, 0.0, UV.y + (m.b - 0.5) * 0.3) * (1.0 - glass);      // splash zone
	vec3 t, b, n = unpack_n(nt, 1.0);
	frame(NORMAL, VERTEX, UV, t, b);
	vec3 gn = NORMAL;
	NORMAL = normalize(gn * n.z + t * n.x + b * n.y);
	float r = nt.z;
	if (door > 0.5) {      // paint on the leaf
		vec2 q = vec2((f.x - 0.5) * bay.x, f.y * bay.y);
		vec3 h = h23(id * 3.1 + seed + 5.0);
		vec3 dc = h.x < 0.2 ? vec3(0.42, 0.02, 0.03) : (h.x < 0.4 ? vec3(0.02, 0.05, 0.18) : (h.x < 0.55 ? vec3(0.02, 0.13, 0.07) : (h.x < 0.7 ? vec3(0.03) : (h.x < 0.8 ? vec3(0.75, 0.42, 0.03) : (h.x < 0.9 ? vec3(0.04, 0.32, 0.38) : vec3(0.7))))));
		float leaf = step(abs(q.x), 0.45) * step(0.14, q.y) * step(q.y, 2.16) * smoothstep(0.35, 0.6, min(a.r, a.b)) * (1.0 - glass);
		c = mix(c, c * dc * 1.3, leaf);
	}
	vec3 e = vec3(0.0);
	if (kind < 2.5) {
		vec3 h = h23(id + vec2(seed * 1.37, seed * 0.71));
		vec3 h2 = h23(id * 1.7 + vec2(seed * 0.33 + 9.0, 4.0));
		float lit = step(1.0 - chance(id, seed, office), h.x);
		if (door > 0.5) lit = step(0.35, h.x);
		vec3 lc = light_colour(h, office);
		float near = 1.0 - smoothstep(0.16, 0.32, fm);
		if (near > 0.0 && glass > 0.01) {
			vec4 w = win[st];
			vec2 q = (f - w.xy) / (w.zw - w.xy);
			// Curtains and blinds.
			float edge = min(q.x, 1.0 - q.x), soft = 0.015 + fm;
			float cur = 0.0, fold = 1.0;
			vec3 cc = 0.45 + 0.4 * cos(6.283 * (h2.y + vec3(0.0, 0.33, 0.67)));
			cc = mix(cc, vec3(0.86, 0.74, 0.56), 0.75);
			float fade = 1.0 - smoothstep(0.01, 0.04, fm);
			if (office < 0.5 && door < 0.5) {
				float side = h2.x < 0.20 ? 0.485 + 0.03 * h.y : (h2.x < 0.80 ? 0.10 + 0.16 * h2.z : -1.0);
				side += 0.02 * sin(q.y * 5.0 + h.z * 9.0);
				cur = 1.0 - smoothstep(side - soft, side + soft, edge);
				fold = 1.0 + 0.28 * sin(q.x * 62.0 + 2.5 * sin(q.x * 17.0)) * fade;
				if (h2.x > 0.93) { cur = smoothstep(h2.z * 0.8 - soft, h2.z * 0.8 + soft, q.y); fold = 1.0; }      // roller blind
			} else if (office > 0.5 && h2.x < 0.35) {      // venetian blind
				float lo = h2.z * 0.8;
				cur = smoothstep(lo - soft, lo + soft, q.y) * mix(0.75, smoothstep(0.15, 0.35, abs(fract(q.y * 26.0) - 0.5) * 2.0), fade);
				cc = vec3(0.75);
			}
			// Interior mapping: one ray against the box room, one fetch from the pre-rendered room.
			vec3 v = normalize(VERTEX);
			vec3 d = vec3(dot(v, t) * 2.0 / bay.x, dot(v, b) * 2.0 / bay.y, max(-dot(v, gn), 0.02) / 3.6);
			vec2 o = f * 2.0 - 1.0;
			vec2 tw = (sign(d.xy) - o) / (abs(d.xy) + 1e-4) * sign(d.xy);
			float k = min(min(tw.x, tw.y), 1.0 / d.z);
			vec3 hit = vec3(o, 0.0) + d * k;
			vec2 ruv = 0.5 + 0.5 * hit.xy / (1.0 + hit.z) * vec2(h2.z < 0.5 ? 1.0 : -1.0, -1.0);
			float rl = office > 0.5 ? 10.0 + floor(h.z * 5.99) : floor(h.z * 9.99);
			vec3 room = textureLod(rooms, vec3(ruv, rl), max(log2(fm * 200.0), 0.0)).rgb;
			room = room * room * 1.25 + room * 0.22;
			room *= mix(vec3(0.22), vec3(1.05, 1.0, 0.95), smoothstep(0.0, 0.75, hit.z));      // the lamp stands deep in the room
			vec3 lamp = lc * lit;
			float tv = step(0.93, h2.y) * (1.0 - office);
			if (tv > 0.5) lamp = vec3(0.30, 0.48, 1.0) * (0.35 + 0.30 * sin(TIME * 9.0 + h.x * 40.0) * sin(TIME * 5.3 + h.y * 9.0) + 0.2 * step(0.6, fract(TIME * 0.7 + h.z)));
			vec3 in_ = room * lamp;
			// Light through cloth: a hot spot where the lamp stands, dark hems, now and then somebody behind it.
			vec2 lp = vec2(0.2 + 0.6 * h.z, 0.55 + 0.35 * h2.y);
			float spot = exp(-2.6 * length((q - lp) * vec2(1.0, 0.8)));
			vec3 cl = cc * lamp * fold * (0.16 + 1.25 * spot) * mix(0.55, 1.0, smoothstep(0.0, 0.25, q.y));
			if (h.y > 0.80 && office < 0.5) {
				vec2 s = (q - vec2(0.25 + 0.5 * h2.z + 0.02 * sin(TIME * 0.4 + h.x * 40.0), 0.0)) * vec2((w.z - w.x) * bay.x, (w.w - w.y) * bay.y);
				float body = min(length((s - vec2(0.0, 0.98)) * vec2(1.25, 1.0)) - 0.13, max(abs(s.x) - 0.24 + 0.10 * smoothstep(0.55, 0.82, s.y), s.y - 0.80));
				cl *= mix(0.22, 1.0, smoothstep(-0.03, 0.06, body));
			}
			e = mix(in_, cl, cur) * glass * near;
			e *= mix(0.45, 1.0, smoothstep(0.0, 0.10, edge)) * mix(0.40, 1.0, smoothstep(0.0, 0.14, 1.0 - q.y));      // shade of the reveal
			c = mix(c, cc * fold * 0.20, cur * glass * near);      // an unlit curtain catches the street light
		}
		if (near < 1.0) {
			float lv = clamp(log2(fm * 2.6), 0.0, 4.0);
			vec3 g0 = far_light(UV, floor(lv), seed, office), g1 = far_light(UV, floor(lv) + 1.0, seed, office);
			e += mix(g0, g1, fract(lv)) * glass * 0.36 * (1.0 - near);
		}
	}
	float metal = 0.0;
	if (st == 8) {      // bronze or blue mirror glass
		vec3 mc = fract(seed * 0.37) < 0.5 ? vec3(0.62, 0.38, 0.20) : vec3(0.22, 0.38, 0.52);
		metal = glass * 0.85;
		c = mix(c, mc, glass * 0.85);
		e *= 0.45;
	}
	if (st == 4) {      // neon tube along the ledge of the deco hotels
		float hh = fract(seed * 0.618);
		vec3 nc = hh < 0.35 ? vec3(1.0, 0.08, 0.42) : (hh < 0.65 ? vec3(0.05, 0.75, 1.0) : (hh < 0.82 ? vec3(0.55, 0.15, 1.0) : vec3(1.0, 0.42, 0.05)));
		float y = (f.y - 0.775) * bay.y, w = 0.022, aa = fw.y * bay.y;
		float tube = (1.0 - smoothstep(w, w + aa, abs(y))) * w / (w + aa * 0.35);
		float halo = exp(-abs(y) * 5.0) * 0.30 + exp(-abs(y) * 22.0) * 0.5;
		e += nc * (tube * 5.0 + halo * (1.0 - glass) * dot(a.rgb, vec3(0.4)));
	}
	ALBEDO = c;
	METALLIC = metal;
	ROUGHNESS = mix(r * (1.0 - 0.15 * wet), 0.06, glass * (1.0 - smoothstep(0.1, 0.5, fm)));
	SPECULAR = mix(0.4, 0.75, glass);
	EMISSION = e * energy * mix(0.12, 1.0, night);
}
