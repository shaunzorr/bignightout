shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;
// Pool of lamp light on the ground. UV 0..1, COLOR = light colour. Pulled a little to the camera in depth only.
global uniform float night;
void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * v;
	vec4 q = PROJECTION_MATRIX * vec4(v.xyz * 0.994, 1.0);
	POSITION.z = q.z / q.w * POSITION.w;
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = max(1.0 - d * d, 0.0);
	a = a * a * a * 0.62 + pow(max(1.0 - d, 0.0), 2.0) * 0.38;      // broad, no visible rim
	ALBEDO = COLOR.rgb;
	// Real lamps light the ground near the camera: the additive pool would only wash the texture out there.
	ALPHA = a * mix(0.16, 0.54, smoothstep(8.0, 45.0, length(VERTEX))) * night;
}
