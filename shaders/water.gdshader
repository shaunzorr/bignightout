shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz;
	float t = TIME;
	vec2 d = vec2(cos(p.x * 0.7 + t * 1.1 + sin(p.y * 0.31)) + 0.6 * cos(p.x * 1.9 + p.y * 1.3 - t * 1.7),
		cos(p.y * 0.55 + t * 0.9 + sin(p.x * 0.43)) + 0.6 * cos(p.y * 2.1 - p.x * 1.1 + t * 1.5));
	vec3 n = normalize(vec3(d.x * 0.05, 1.0, d.y * 0.05));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = vec3(0.008, 0.016, 0.022);
	ROUGHNESS = 0.05;
	SPECULAR = 0.7;
}
