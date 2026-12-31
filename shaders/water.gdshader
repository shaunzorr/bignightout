shader_type spatial;
// Sea and river. COLOR.r = foam at the shore.
#include "res://shaders/surf.gdshaderinc"
uniform sampler2D wave_n : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wp;
varying float foam;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; foam = COLOR.r; }
void fragment() {
	vec2 p = wp.xz;
	float t = TIME;
	vec3 a = texture(wave_n, p / 23.0 + t * vec2(0.013, 0.009)).xyz;
	vec3 b = texture(wave_n, p.yx / 9.7 + t * vec2(-0.021, 0.017)).xyz;
	vec3 c = texture(wave_n, p / 3.1 + t * vec2(0.03, -0.035)).xyz;
	float dist = length(VERTEX);
	vec2 s = (a.xy - 0.5) * 0.9 + (b.xy - 0.5) * 0.7 + (c.xy - 0.5) * 0.5 * smoothstep(60.0, 5.0, dist);
	s *= mix(0.55, 0.30, smoothstep(20.0, 400.0, dist));
	vec3 wn = normalize(vec3(s.x, 1.0, -s.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// Lights of the far shore, drawn into the reflection by azimuth: warm columns that the waves break up.
	vec3 v = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 r = reflect(v, normalize(vec3(s.x * 1.4, 1.0, -s.y * 1.4)));
	float f = 0.02 + 0.98 * pow(1.0 - max(dot(-v, wn), 0.0), 5.0);
	f *= smoothstep(0.55, 0.12, -v.y);      // the glow belongs to the horizon, not to the view from above
	float az = atan(r.z, r.x) * 38.0;
	vec3 glow = vec3(0.0);
	for (int k = 0; k < 2; k++) {
		float u = az * (k == 0 ? 1.0 : 2.7) + float(k) * 13.0;
		vec3 h = h23(vec2(floor(u), float(k)));
		float w = smoothstep(0.5, 0.1, abs(fract(u) - 0.5));
		vec3 lc = h.x < 0.62 ? vec3(1.0, 0.56, 0.22) : (h.x < 0.8 ? vec3(0.75, 0.85, 1.0) : (h.x < 0.9 ? vec3(1.0, 0.12, 0.45) : vec3(0.1, 0.8, 1.0)));
		glow += lc * w * step(0.35, h.y) * h.z * exp(-max(r.y, 0.0) * (7.0 + 14.0 * h.y));
	}
	glow *= 1.0 - smoothstep(260.0, 800.0, dist);      // no colour stripes at the horizon
	glow += vec3(0.30, 0.17, 0.10) * mix(1.0, 0.35, smoothstep(400.0, 1500.0, dist)) * exp(-max(r.y, 0.0) * 6.0);
	float fm = texture(wave_n, p / 5.0 + s * 0.05 + t * vec2(0.012, 0.0)).z;
	float line = foam * (0.75 + 0.25 * sin(t * 0.7 + p.x * 0.05 + p.y * 0.04));
	float fo = smoothstep(1.10 - line, 1.50 - line, fm);
	fo = max(fo, smoothstep(0.90, 1.0, line) * fm);
	ALBEDO = mix(vec3(0.0015, 0.005, 0.0075), vec3(0.50, 0.56, 0.58), fo * 0.85);
	ROUGHNESS = mix(mix(0.10, 0.38, smoothstep(15.0, 200.0, dist))      /* rough far away: no mirror image of the clouds */, 0.8, fo);
	SPECULAR = 0.22;
	EMISSION = (glow * f * 0.48 * (1.0 - fo) + vec3(0.0008, 0.0022, 0.0032)) * mix(0.3, 1.0, night);
}
