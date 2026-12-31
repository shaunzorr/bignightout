shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Leaf cards. UV = image coordinates (stem at v = 1). UV2.x = weight of the wind. COLOR = tint.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cut = 0.42;
uniform float sway = 1.0;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * 1.1 + dot(o.xz, vec2(0.13, 0.17));
	float gust = 0.55 + 0.45 * sin(t * 0.37 + w.x * 0.05);
	vec3 d = vec3(sin(t + w.y * 0.35), 0.25 * sin(t * 1.7 + w.x), cos(t * 0.83 + w.y * 0.3)) * 0.10 * gust;
	d += vec3(sin(t * 5.3 + w.x * 4.0 + w.y * 3.0), sin(t * 6.1 + w.z * 4.0), cos(t * 4.7 + w.y * 5.0)) * 0.018;
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * d) * UV2.x * sway;
}
void fragment() {
	vec4 a = texture(tex_a, UV);
	// Mipmaps thin the leaves out: raise the opacity with the distance, so that far trees stay full.
	float lod = max(0.0, log2(max(length(dFdx(UV)), length(dFdy(UV))) * 512.0));
	ALPHA = clamp(a.a * (1.0 + min(lod, 4.0) * 0.12), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = cut;
	if (!FRONT_FACING) NORMAL = -NORMAL;      // normals point away from the crown on both sides
	vec3 c = a.rgb * COLOR.rgb;
	ALBEDO = c;
	ROUGHNESS = mix(0.72, 0.45, wet);
	SPECULAR = 0.3;
	BACKLIGHT = c * vec3(0.75, 0.85, 0.35);
}
