shader_type canvas_item;
float h11(float p) { return fract(sin(p * 127.1) * 43758.5); }
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5); }
void fragment() {
	vec2 uv = UV;
	vec3 c = mix(vec3(0.02, 0.02, 0.07), vec3(0.22, 0.05, 0.16), pow(uv.y, 1.6));
	c += vec3(1.0, 0.3, 0.45) * 0.18 * exp(-pow((uv.y - 0.78) * 5.0, 2.0));
	c += step(0.9975, h21(floor(uv * vec2(420.0, 236.0)))) * (1.0 - uv.y) * 0.8;
	float md = length((uv - vec2(0.72, 0.24)) * vec2(1.78, 1.0));
	c = mix(c, vec3(0.95, 0.9, 0.85), smoothstep(0.09, 0.087, md));
	c += vec3(0.5, 0.3, 0.45) * 0.25 * exp(-md * 7.0);
	for (int l = 0; l < 3; l++) {
		float fl = float(l);
		float n = 14.0 + fl * 9.0 - fl * fl * 4.0;
		float x = uv.x * n + TIME * (0.03 + 0.035 * fl) + fl * 17.0;
		float id = floor(x);
		float h = 0.3 + 0.34 * h11(id + fl * 31.0) - fl * 0.09;
		float top = 0.92 - h;
		if (uv.y > top) {
			vec3 b = mix(vec3(0.09, 0.05, 0.13), vec3(0.015, 0.012, 0.03), (fl + 1.0) / 3.0);
			vec2 w = vec2(fract(x) * 7.0, (uv.y - top) * (60.0 - fl * 12.0));
			float on = step(0.66, h21(floor(w) + id * 7.0 + fl * 3.0));
			vec2 f = fract(w);
			float r = step(0.25, f.x) * step(f.x, 0.75) * step(0.3, f.y) * step(f.y, 0.75);
			c = b + on * r * mix(vec3(1.0, 0.75, 0.4), vec3(1.0, 0.3, 0.6), step(0.93, h21(floor(w) + 3.0))) * (0.25 + 0.25 * fl);
		}
	}
	if (uv.y > 0.92) {
		float d = (uv.y - 0.92) / 0.08;
		c = vec3(0.02, 0.018, 0.03) + vec3(0.6, 0.12, 0.3) * 0.12 * (1.0 - d);
		c += vec3(0.8, 0.75, 0.6) * step(fract(uv.x * 9.0 + TIME * 0.4), 0.5) * smoothstep(0.05, 0.02, abs(d - 0.5)) * 0.5;
	}
	COLOR = vec4(c, 1.0);
}
