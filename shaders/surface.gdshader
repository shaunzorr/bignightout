shader_type spatial;
// Walls, roofs, bark, hedges. UV in metres (y up). COLOR = tint.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
uniform float size = 3.0;
uniform float bump = 1.0;
uniform float metal = 0.0;
uniform float weather = 1.0;      // strength of the large stains
uniform vec3 back = vec3(0.0);    // light that shines through (hedge)
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = vec2(UV.x, -UV.y) / size;
	vec4 a = texture(tex_a, uv);
	vec3 nt = texture(tex_n, uv).xyz;
	vec4 m = texture(macro, vec2(wp.x + wp.z, wp.y * 0.6 + wp.x * 0.2) * 0.043);
	vec3 t, b, n = unpack_n(nt, bump);
	frame(NORMAL, VERTEX, UV, t, b);
	vec3 gn = NORMAL;
	NORMAL = normalize(gn * n.z + t * n.x + b * n.y);
	float up = clamp((INV_VIEW_MATRIX * vec4(gn, 0.0)).y, 0.0, 1.0);
	float w = wet * mix(0.35, 1.0, up);
	ALBEDO = a.rgb * COLOR.rgb * mix(1.0, 0.68 + 0.64 * m.g, weather) * (1.0 - 0.30 * w);
	ROUGHNESS = nt.z * (1.0 - 0.45 * w);
	METALLIC = metal * smoothstep(0.75, 0.45, nt.z);
	SPECULAR = 0.45;
	BACKLIGHT = back;
}
