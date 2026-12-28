shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;
global uniform float night;
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = pow(max(1.0 - d, 0.0), 2.0);
	ALBEDO = COLOR.rgb;
	ALPHA = a * 0.34 * night;
}
