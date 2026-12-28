shader_type spatial;
void fragment() {
	vec2 c = floor(UV / 1.25);
	vec2 f = fract(UV / 1.25);
	float beat = floor(TIME * 2.1);
	float h = fract(sin(dot(c + beat * 1.7, vec2(12.98, 78.23))) * 43758.5);
	vec3 col = 0.5 + 0.5 * cos(6.283 * (h + vec3(0.0, 0.33, 0.67)));
	float edge = step(0.05, f.x) * step(0.05, f.y);
	float pulse = 0.35 + 0.65 * exp(-3.0 * fract(TIME * 2.1));
	ALBEDO = vec3(0.03);
	EMISSION = col * edge * pulse * step(0.35, h) * 0.9;
	ROUGHNESS = 0.12;
}
