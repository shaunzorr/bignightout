shader_type sky;
uniform float dawn = 0.0;
uniform float cloud = 0.4;
float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
void sky() {
	float y = EYEDIR.y;
	float up = max(y, 0.0);
	vec3 c = mix(vec3(0.075, 0.05, 0.07), vec3(0.008, 0.013, 0.035), pow(up, 0.4));
	c += vec3(0.10, 0.045, 0.015) * exp(-up * 9.0);
	vec3 dc = mix(vec3(0.85, 0.42, 0.22), vec3(0.18, 0.28, 0.5), pow(up, 0.45));
	dc += vec3(0.6, 0.25, 0.05) * pow(max(dot(EYEDIR, normalize(vec3(1.0, 0.05, 0.1))), 0.0), 6.0);
	c = mix(c, dc * 0.6, dawn);
	if (!AT_CUBEMAP_PASS) {
		vec2 sp = EYEDIR.xz / (abs(y) + 0.35) * 90.0;
		float s = h21(floor(sp));
		float d = length(fract(sp) - 0.5);
		c += vec3(0.8, 0.85, 1.0) * step(0.985, s) * smoothstep(0.32, 0.0, d) * smoothstep(0.05, 0.4, y) * (1.0 - dawn) * 0.7;
		vec3 md = normalize(vec3(-0.45, 0.55, -0.6));
		float m = dot(EYEDIR, md);
		c += vec3(0.9, 0.93, 1.0) * smoothstep(0.99955, 0.99965, m) * (0.8 + 0.3 * vn(EYEDIR.xy * 90.0));
		c += vec3(0.1, 0.12, 0.17) * pow(max(m, 0.0), 180.0);
	}
	if (y > 0.0) {
		vec2 cp = EYEDIR.xz / (y + 0.18) * 1.6 + TIME * 0.006;
		float n = vn(cp) * 0.5 + vn(cp * 2.1) * 0.3 + vn(cp * 4.7) * 0.2;
		float k = smoothstep(0.75 - cloud * 0.5, 0.95, n) * smoothstep(0.0, 0.2, y);
		c = mix(c, mix(vec3(0.05, 0.035, 0.035), vec3(0.7, 0.4, 0.32), dawn), k * 0.75);
	}
	COLOR = c;
}
