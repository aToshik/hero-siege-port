// Море Мглы под островами. Шум берётся из текстуры: на телефоне это в разы дешевле, чем считать его.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 deep_col : source_color = vec3(0.02, 0.012, 0.045);
uniform vec3 mid_col : source_color = vec3(0.1, 0.05, 0.17);
uniform vec3 hi_col : source_color = vec3(0.32, 0.22, 0.45);
uniform vec2 lh_pos = vec2(-14.4, 0.0);
uniform float light_r = 18.0;

varying vec2 wxz;

void vertex() { wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }

void fragment() {
	float t = TIME * 0.006;
	float a = texture(noise_tex, wxz * 0.012 + vec2(t, -t * 0.6)).r;
	float b = texture(noise_tex, wxz * 0.031 - vec2(t * 1.7, t)).r;
	float n = a * 0.65 + b * 0.35;
	vec3 c = mix(deep_col, mid_col, smoothstep(0.3, 0.75, n));
	c = mix(c, hi_col, smoothstep(0.62, 0.85, b) * 0.35);
	float d = length(wxz - lh_pos);
	c += vec3(0.55, 0.38, 0.15) * smoothstep(light_r * 1.4, 0.0, d) * 0.35;
	ALBEDO = c;
}
