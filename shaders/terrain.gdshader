shader_type spatial;
// Grass land. COLOR.r = sand, COLOR.g = dirt, COLOR.b = rock weight. Steep slopes turn into rock by themselves.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 p = wp.xz;
	vec2 px = dFdx(p), py = dFdy(p);
	vec4 m0 = texture(macro, p * 0.0113), m1 = texture(macro, p * 0.067 + 0.37);
	float slope = 1.0 - wn.y;
	float rock = clamp(COLOR.b + smoothstep(0.24, 0.42, slope + (m1.g - 0.5) * 0.16), 0.0, 1.0);
	float sand = clamp(COLOR.r * 1.2 + (m1.g - 0.5) * 0.7 * step(0.02, COLOR.r), 0.0, 1.0);
	sand = smoothstep(0.3, 0.7, sand);
	float dirt = max(COLOR.g, smoothstep(0.72, 0.86, m0.g * 0.5 + m1.r * 0.5) * 0.8);
	// Grass, two scales.
	vec2 q = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * p / 5.3;
	vec4 a = mix(texture(grass_a, p / 2.5), texture(grass_a, q), smoothstep(0.35, 0.65, m1.g) * 0.7);
	vec3 nt = texture(grass_n, p / 2.5).xyz;
	vec3 tint = mix(vec3(0.70, 0.82, 0.70), vec3(1.20, 1.12, 0.82), smoothstep(0.25, 0.8, m0.r));
	float tuft = texture(macro, p * 0.31).g;      // clumps that survive where the blades blur out
	a.rgb *= tint * (0.70 + 0.5 * m1.g) * (0.55 + 0.95 * tuft);
	if (dirt > 0.01) {
		vec4 d = textureGrad(dirt_a, p / 2.5, px / 2.5, py / 2.5);
		float w = smoothstep(-0.18, 0.18, dirt * 1.6 - 0.8 + (d.a - a.a) * 0.5 + (m1.b - 0.5) * 0.4);
		a = mix(a, d, w);
		nt.xy = mix(nt.xy, vec2(0.5), w * 0.4);
	}
	if (sand > 0.01) {
		a = mix(a, textureGrad(sand_a, p / 2.5, px / 2.5, py / 2.5), sand);
		nt = mix(nt, textureGrad(sand_n, p / 2.5, px / 2.5, py / 2.5).xyz, sand);
	}
	vec3 n = flat_n(wn, normalize(unpack_n(nt, 0.9)));
	float r = nt.z;
	if (rock > 0.01) {      // the two most important projections of three
		vec3 w = pow(abs(wn), vec3(5.0));
		vec2 u0 = abs(wn.x) > abs(wn.z) ? wp.zy : wp.xy;
		vec2 dx = abs(wn.x) > abs(wn.z) ? dFdx(wp).zy : dFdx(wp).xy, dy = abs(wn.x) > abs(wn.z) ? dFdy(wp).zy : dFdy(wp).xy;
		float top = w.y / (w.x + w.y + w.z);
		vec2 f = vec2(1.0, -1.0) / 4.0;
		vec4 ra = mix(textureGrad(rock_a, u0 * f, dx * f, dy * f), textureGrad(rock_a, p / 4.0, px / 4.0, py / 4.0), top);
		vec3 rn = textureGrad(rock_n, u0 * f, dx * f, dy * f).xyz;
		vec3 t = abs(wn.x) > abs(wn.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		t = normalize(t - wn * dot(t, wn));
		vec3 b = normalize(vec3(0.0, 1.0, 0.0) - wn * wn.y + vec3(0.0, 0.0, 0.001));
		vec3 k = unpack_n(rn, 1.0);
		float m = smoothstep(0.25, 0.75, rock + (ra.a - 0.5) * 0.5);
		a = mix(a, ra * (0.7 + 0.6 * m0.g), m);
		n = normalize(mix(n, wn * k.z + (t * k.x + b * k.y) * (1.0 - top * 0.7), m));
		r = mix(r, rn.z, m);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = a.rgb * (1.0 - 0.22 * wet);
	ROUGHNESS = r * (1.0 - 0.18 * wet);
	SPECULAR = 0.35;
}
