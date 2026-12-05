// Море Мглы под островами: медленно клубящийся фиолетовый туман без текстур.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform vec3 deep_col : source_color = vec3(0.07, 0.04, 0.13);
uniform vec3 mid_col : source_color = vec3(0.26, 0.12, 0.38);
uniform vec3 hi_col : source_color = vec3(0.62, 0.42, 0.78);
uniform vec2 lh_pos = vec2(-14.4, 0.0);
uniform float light_r = 18.0;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
	return v;
}

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz * 0.06;
	float t = TIME * 0.03;
	float n = fbm(p + vec2(t, -t * 0.6) + fbm(p * 1.7 - vec2(t * 0.8, t)) * 1.2);
	float wisp = smoothstep(0.55, 0.85, fbm(p * 2.5 + vec2(-t * 2.0, t)));
	vec3 c = mix(deep_col, mid_col, smoothstep(0.25, 0.8, n));
	c = mix(c, hi_col, wisp * 0.35);
	// тёплый отблеск Маяка на Мгле
	float d = length(wpos.xz - lh_pos);
	c += vec3(0.55, 0.38, 0.15) * smoothstep(light_r * 1.4, 0.0, d) * 0.35;
	ALBEDO = c;
}
