// Shared helpers of the world surface shaders.
// Texture pairs: *_a = albedo + height, *_n = normal xy (OpenGL) + roughness in blue.
global uniform float night;
global uniform float wet;

float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
vec3 h23(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }

vec3 unpack_n(vec3 t, float k) {
	vec2 n = (t.xy * 2.0 - 1.0) * k;
	return vec3(n, sqrt(max(1.0 - dot(n, n), 0.05)));
}

// Tangent frame from the screen derivatives of position and UV. The meshes have no tangents.
void frame(vec3 n, vec3 p, vec2 uv, out vec3 t, out vec3 b) {
	vec3 px = dFdx(p), py = dFdy(p);
	vec2 ux = dFdx(uv), uy = dFdy(uv);
	vec3 a = cross(py, n), c = cross(n, px);
	float s = sign(dot(px, a));
	t = (a * ux.x + c * uy.x) * s;
	b = (a * ux.y + c * uy.y) * s;
	t *= inversesqrt(max(dot(t, t), 1e-20));
	b *= inversesqrt(max(dot(b, b), 1e-20));
}

// World normal for textures that are laid on the ground with uv = world xz (image up = -Z).
vec3 flat_n(vec3 n, vec3 m) {
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
	return normalize(n * m.z + t * m.x + cross(n, t) * m.y);
}

// Coverage of water on the ground, 0..1. m = two octaves of the macro texture.
float puddle(float m, float height, float extra) {
	float edge = 0.79 - 0.25 * wet - extra;
	return smoothstep(edge, edge + 0.07, m - (height - 0.5) * 0.05) * step(0.02, wet);
}
