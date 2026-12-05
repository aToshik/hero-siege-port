// Слой Мглы поверх мира: прозрачен в круге света Маяка, густеет к гнезду.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;

uniform vec3 col : source_color = vec3(0.36, 0.18, 0.5);
uniform vec2 lh_pos = vec2(-14.4, 0.0);
uniform float light_r = 18.0;
uniform vec2 nest_pos = vec2(17.0, 0.0);
uniform float density = 0.6;
uniform float scale = 0.12;
uniform float speed = 0.05;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.07 + vec2(5.3, 1.1); a *= 0.5; }
	return v;
}

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz * scale;
	float t = TIME * speed;
	float n = fbm(p + vec2(t, t * 0.4) + fbm(p * 0.7 - vec2(t, 0.0)));
	float d = length(wpos.xz - lh_pos);
	float clear_k = smoothstep(light_r * 0.75, light_r * 1.15, d);   // 0 в свете, 1 снаружи
	float nest_k = smoothstep(10.0, 3.0, length(wpos.xz - nest_pos));
	float a = smoothstep(0.42, 0.85, n) * density * clear_k + nest_k * 0.2 * n;
	ALBEDO = mix(col, col * 1.6 + vec3(0.1), smoothstep(0.6, 0.9, n));
	ALPHA = clamp(a, 0.0, 0.92);
}
