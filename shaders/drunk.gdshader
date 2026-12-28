shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float amount = 0.0;
uniform float hurt = 0.0;
uniform float grey = 0.0;
void fragment() {
	vec2 uv = SCREEN_UV;
	float a = amount;
	float t = TIME;
	uv += a * 0.012 * vec2(sin(uv.y * 5.0 + t * 1.1), cos(uv.x * 4.0 + t * 0.9));
	vec2 off = a * vec2(0.016 * sin(t * 0.7), 0.007 * cos(t * 0.53));
	vec2 c = uv - 0.5;
	float ca = a * 0.006 * dot(c, c) * 4.0;
	vec3 p = vec3(texture(screen, uv + off + c * ca).r, texture(screen, uv + off).g, texture(screen, uv + off - c * ca).b);
	vec3 q = texture(screen, uv - off).rgb;
	vec3 col = mix(p, q, 0.45 * smoothstep(0.1, 0.5, a));
	float v = smoothstep(0.35, 0.95, length(c) * (1.0 + a * 0.25));
	col *= 1.0 - v * (0.35 + 0.35 * a);
	col = mix(col, vec3(0.5, 0.0, 0.0), hurt * smoothstep(0.2, 0.8, length(c)));
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))), grey);
	COLOR = vec4(col, 1.0);
}
