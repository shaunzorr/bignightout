shader_type spatial;
// World-XZ mapped ground: asphalt, paving, setts, concrete, dirt, sand, gravel, grass, and the zebra crossing. COLOR = tint.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
uniform float size = 3.0;        // metres per tile
uniform float blend2 = 0.5;      // weight of the second, rotated and larger layer (0 for bricks and slabs)
uniform float bump = 1.0;
uniform float pools = 1.0;       // how easily puddles form
uniform float zebra = 0.0;
uniform float lush = 0.0;        // clumps of grass
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Kerb faces and steps: project from the side, or the texture would smear.
	vec2 p = abs(wn.y) > 0.5 ? wp.xz : vec2(abs(wn.x) > abs(wn.z) ? wp.z : wp.x, -wp.y);
	vec4 m0 = texture(macro, p * 0.0131), m1 = texture(macro, p * 0.071 + 0.37);
	vec4 a = texture(tex_a, p / size);
	vec3 nt = texture(tex_n, p / size).xyz;
	float k = 0.0;
	if (blend2 > 0.0) {      // the second layer hides the tiling
		vec2 q = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * p / (size * 1.73);
		k = smoothstep(0.35, 0.65, m1.g) * blend2;
		a = mix(a, texture(tex_a, q), k);
	}
	vec3 n = unpack_n(nt, bump * (1.0 - 0.5 * k));
	vec3 c = a.rgb * COLOR.rgb * (0.70 + 0.36 * m0.r + 0.24 * m1.g);
	c *= mix(vec3(1.0), vec3(1.05, 1.0, 0.92), m0.g);
	if (lush > 0.0) c *= mix(1.0, 0.60 + 0.95 * texture(macro, p * 0.31).g, lush);
	float r = nt.z;
	if (zebra > 0.5) {
		float w = fwidth(UV.x) + 0.012;
		float s = abs(fract(UV.x + 0.25) - 0.5);
		float wear = smoothstep(0.30, 0.52, a.a * 0.45 + m1.b * 0.35 + m1.r * 0.3);
		float t = smoothstep(0.25 + w, 0.25 - w, s) * mix(0.35, 0.95, wear);
		c = mix(c, vec3(0.62, 0.61, 0.57), t);
		r = mix(r, 0.55, t);
	}
	float up = smoothstep(0.85, 0.99, wn.y);
	float pd = puddle(m0.g * 0.55 + m1.r * 0.45, a.a, 0.0) * pools * up;
	float damp = wet * mix(0.55, 1.0, pd);
	c *= 1.0 - 0.42 * damp;
	n.xy *= 1.0 - 0.92 * pd;
	NORMAL = normalize((VIEW_MATRIX * vec4(flat_n(wn, normalize(n)), 0.0)).xyz);
	ALBEDO = c;
	ROUGHNESS = mix(mix(r, r * 0.55, wet * step(0.01, pools)), 0.04, pd);
	SPECULAR = 0.5;
}
