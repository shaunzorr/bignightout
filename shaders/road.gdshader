shader_type spatial;
// Road strip. UV = (across from the centre in m, along in m). UV2 = (half width in m, class 0 street, 1 main road, 2 lane, 3 bridge). COLOR = tint.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D decal_a : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

float line(float d, float half_w, float aa) { return 1.0 - smoothstep(half_w - aa * 0.5, half_w + aa * 0.5, abs(d)); }

void fragment() {
	float x = UV.x, s = UV.y, hw = UV2.x;
	float cls = floor(UV2.y + 0.5);
	vec2 p = wp.xz;
	vec4 m0 = texture(macro, p * 0.0131), m1 = texture(macro, p * 0.071 + 0.37);
	vec4 a = texture(tex_a, p / 3.0);
	vec4 aw = texture(worn_a, vec2(x, s) / 5.0 + 0.13);
	float k = smoothstep(0.40, 0.58, m0.r * 0.6 + m0.g * 0.4 + (cls == 2.0 ? 0.10 : 0.0));
	vec3 nt = mix(texture(tex_n, p / 3.0).xyz, texture(worn_n, vec2(x, s) / 5.0 + 0.13).xyz, k);
	a = mix(a, aw, k);
	vec3 n = unpack_n(nt, 1.0);
	vec3 c = a.rgb * COLOR.rgb * (0.72 + 0.32 * m0.r + 0.24 * m1.g);
	float r = nt.z;
	// Lanes: polished wheel tracks, an oily strip between them.
	float lanes = hw > 6.2 ? 2.0 : 1.0;
	float lw = hw / lanes;
	float lx = abs(mod(abs(x), lw) - lw * 0.5);
	float track = smoothstep(0.42, 0.10, abs(lx - 0.78)) * step(1.6, lw);
	float oil = smoothstep(0.40, 0.0, lx) * step(1.6, lw);
	c *= 1.0 + 0.13 * track * m1.g * 2.0 - 0.26 * oil * smoothstep(0.35, 0.7, m1.r);
	r -= 0.12 * track;
	// Gutter dirt.
	float g = hw - abs(x);
	float gut = smoothstep(0.75, 0.05, g + (m1.g - 0.5) * 0.7);
	c = mix(c, vec3(0.032, 0.028, 0.022), gut * 0.6);
	// Manholes, covers, gullies.
	vec2 cell = vec2(floor(s / 13.0), 0.0);
	vec3 h = h23(cell + floor(hw * 7.0) + floor(m0.a * 0.0));
	float kind = h.x < 0.34 ? 0.0 : (h.x < 0.55 ? 1.0 : 2.0);
	vec2 dc = vec2(kind == 2.0 ? (h.y < 0.5 ? -1.0 : 1.0) * (hw - 0.30) : (h.y * 2.0 - 1.0) * (hw - 1.2), (cell.x + 0.25 + 0.5 * h.z) * 13.0);
	vec2 q = (vec2(x, s) - dc) / (kind == 1.0 ? vec2(1.1) : (kind == 2.0 ? vec2(0.52) : vec2(0.74)));
	if (kind == 2.0) q = q.yx;
	if (max(abs(q.x), abs(q.y)) < 0.5) {
		vec2 du = fwidth(vec2(x, s));
		vec4 d = textureLod(decal_a, (q + 0.5 + vec2(kind == 1.0 ? 1.0 : 0.0, kind == 2.0 ? 1.0 : 0.0)) * 0.5, max(log2(max(du.x, du.y) * 340.0), 0.0));
		c = mix(c, d.rgb, d.a);
		r = mix(r, 0.42, d.a);
	}
	// Paint.
	float ax = fwidth(x) + 0.008, as = fwidth(s) + 0.01;
	float white = 0.0, yellow = 0.0;
	if (cls < 0.5) {
		float t = abs(mod(s, 6.0) - 1.0);
		if (hw > 2.6) white = line(x, 0.055, ax) * line(t, 1.0, as);
	} else if (cls < 1.5 || cls > 2.5) {
		float t = abs(mod(s, 6.0) - 2.0);
		white = line(x, 0.06, ax) * line(t, 2.0, as);
		if (cls > 2.5) white = max(line(abs(x) - 0.12, 0.05, ax), line(g - 0.25, 0.06, ax));
		if (lanes > 1.5) white = max(white, line(abs(x) - lw, 0.05, ax) * line(abs(mod(s, 6.0) - 1.0), 1.0, as));
	} else {
		white = line(g - 0.22, 0.05, ax);
		if (hw > 2.7) white = max(white, line(x, 0.05, ax) * line(abs(mod(s, 9.0) - 1.5), 1.5, as));
	}
	if (cls < 1.5) {      // double yellow lines, not on every stretch of a side street
		float on = cls > 0.5 ? 1.0 : step(0.45, h21(vec2(floor(s / 48.0), floor(hw * 10.0) + step(0.0, x))));
		yellow = max(line(g - 0.27, 0.038, ax), line(g - 0.43, 0.038, ax)) * on;
	}
	float wear = smoothstep(0.32, 0.56, a.a * 0.40 + m1.b * 0.35 + m1.r * 0.38 - track * 0.05);
	float pt = max(white, yellow) * mix(0.25, 0.93, wear);
	c = mix(c, yellow > white ? vec3(0.62, 0.40, 0.035) : vec3(0.66, 0.65, 0.61), pt);
	r = mix(r, 0.5, pt);
	n.xy *= 1.0 - 0.6 * pt;
	// Cat's eyes on the centre line.
	float stud = 0.0;
	if (cls > 0.5) {
		vec2 e = vec2(x, mod(s, 6.0) - 5.0) / vec2(0.055, 0.045);
		stud = step(max(abs(e.x), abs(e.y)), 1.0) * smoothstep(60.0, 10.0, -VERTEX.z);
	}
	if (cls > 2.5) c *= 1.0 - 0.7 * line(mod(s, 14.0) - 7.0, 0.05, as);      // expansion joints
	float pd = puddle(m0.g * 0.55 + m1.r * 0.45, a.a, 0.10 * gut + 0.03 * track);
	c *= 1.0 - 0.42 * wet * mix(0.55, 1.0, pd);
	n.xy *= 1.0 - 0.94 * pd;
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * vec4(flat_n(wn, normalize(n)), 0.0)).xyz);
	ALBEDO = c;
	ROUGHNESS = mix(mix(r, r * 0.55, wet), 0.035, pd);
	SPECULAR = 0.5;
	EMISSION = vec3(0.9, 0.85, 0.7) * stud * 0.35 * night;
}
