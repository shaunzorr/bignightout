shader_type spatial;
// UV = (across from the centre in m, along in m). COLOR.r: 0 road, 0.25 junction, 0.5 pavement, 0.75 zebra. COLOR.g = length / 200.
global uniform float wet;
varying vec3 wp;

float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	float k = COLOR.r;
	float n = vn(wp.xz * 0.35) * 0.6 + vn(wp.xz * 1.7) * 0.4;
	float near = 1.0 - smoothstep(20.0, 60.0, length(VERTEX));
	float grain = mix(0.5, vn(mod(wp.xz, 32.0) * 23.0), near);
	vec3 a = vec3(0.055, 0.056, 0.062) * (0.75 + 0.35 * n + 0.25 * grain);
	float x = UV.x, s = UV.y;
	float aa = fwidth(x) + 0.01;
	float paint = 0.0;
	vec3 pc = vec3(0.62);
	float wear = 0.55 + 0.45 * smoothstep(0.25, 0.5, vn(wp.xz * 2.3));
	if (k < 0.12) {
		float len = COLOR.g * 200.0;
		float dash = step(fract(s / 6.0), 0.5);
		paint = (1.0 - smoothstep(0.06, 0.06 + aa, abs(x))) * dash;
		float dy = smoothstep(0.05, 0.05 + aa, abs(abs(x) - 4.62)) ;
		if (abs(x) > 4.2) { paint = max(paint, 1.0 - dy); pc = mix(pc, vec3(0.65, 0.5, 0.08), step(4.2, abs(x))); }
		// Give-way line on the approach side (left lane).
		float e0 = s, e1 = len - s;
		if (min(e0, e1) < 1.0 && min(e0, e1) > 0.5) paint = max(paint, step(fract(x * 1.2), 0.6));
	} else if (k > 0.62) {
		paint = step(fract(x), 0.5) * step(abs(x), 4.5);
	} else if (k > 0.4) {
		vec2 t = wp.xz / vec2(0.9, 0.6);
		t.x += 0.5 * mod(floor(t.y), 2.0);
		vec2 tf = fract(t);
		vec2 fw = fwidth(t);
		float line = max(1.0 - smoothstep(0.03, 0.03 + fw.x, tf.x), 1.0 - smoothstep(0.04, 0.04 + fw.y, tf.y));
		a = vec3(0.15, 0.147, 0.14) * (0.78 + 0.3 * h21(floor(t)) * near + 0.25 * n);
		a *= 1.0 - 0.5 * line * near;
	}
	a = mix(a, pc * 0.8, paint * wear);
	float puddle = smoothstep(0.52, 0.72, vn(wp.xz * 0.16 + 9.0) * 0.7 + n * 0.3 + wet * 0.35);
	if (k > 0.4 && k < 0.6) puddle *= 0.4;
	ALBEDO = a * mix(1.0, 0.55, puddle * 0.8);
	ROUGHNESS = mix(mix(0.78, 0.42, wet), 0.06, puddle);
	SPECULAR = 0.5;
}
