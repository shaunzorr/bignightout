shader_type spatial;
// Shop fronts. UV.x in shops of 6 m, UV.y 0..1 from the pavement to 3.8 m. UV2.x = seed. COLOR = tint.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2DArray tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray tex_n : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float energy = 1.9;
const float COUNT = 20.0;
void fragment() {
	float id = floor(UV.x);
	float seed = floor(UV2.x + 0.5);
	// Step 7 has no factor in common with 20: neighbours always differ.
	float layer = mod(floor(h21(vec2(seed, 3.7)) * COUNT) + id * 7.0, COUNT);
	vec3 h = h23(vec2(id * 3.0 + seed, seed * 1.7));
	vec2 uv = vec2(UV.x - id, 1.0 - UV.y);
	vec2 dx = dFdx(vec2(UV.x, -UV.y)), dy = dFdy(vec2(UV.x, -UV.y));
	vec4 a = textureGrad(tex_a, vec3(uv, layer), dx, dy);
	vec3 nt = textureGrad(tex_n, vec3(uv, layer), dx, dy).xyz;
	vec3 t, b, n = unpack_n(nt, 1.0);
	frame(NORMAL, VERTEX, UV * vec2(6.0, 3.8), t, b);
	NORMAL = normalize(NORMAL * n.z + t * n.x + b * n.y);
	ALBEDO = a.rgb * COLOR.rgb * (1.0 - 0.75 * a.a);
	ROUGHNESS = nt.z * mix(1.0, 0.8, wet);
	SPECULAR = 0.55;
	float lit = h.x < 0.16 ? 0.22 : 0.85 + 0.35 * h.y;                       // some have only the night light on
	if (h.z > 0.95) lit *= 0.55 + 0.45 * step(0.35, fract(sin(floor(TIME * 11.0) * 12.7 + id) * 437.5));   // broken tube
	// Slightly more saturation than the paint: this is light, not a surface.
	vec3 e = a.rgb * a.rgb * 0.75 + a.rgb * 0.35;
	EMISSION = e * a.a * lit * energy * mix(0.12, 1.0, night);
}
