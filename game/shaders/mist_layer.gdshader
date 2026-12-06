// Слой Мглы поверх мира: прозрачен в круге света Маяка, густеет к гнезду.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 col : source_color = vec3(0.15, 0.09, 0.25);
uniform float vignette = 0.0;   // затемнение краёв кадра: бесплатно, слой и так рисуется на весь экран
uniform vec3 holes[4];          // x, z, радиус: Мгла расступается у своего героя во тьме и у зажжённых огней крыла
uniform float dark = 0.0;       // Тьма своего героя 0..1: виньетка сужается и густеет
uniform vec2 lh_pos = vec2(-14.4, 0.0);
uniform float light_r = 18.0;
uniform vec2 nest_pos = vec2(17.0, 0.0);
uniform float density = 0.6;
uniform float scale = 0.12;
uniform float speed = 0.05;

varying vec2 wxz;

void vertex() { wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }

void fragment() {
	float t = TIME * speed * 0.1;
	float n = texture(noise_tex, wxz * scale * 0.25 + vec2(t, t * 0.4)).r * 0.6
		+ texture(noise_tex, wxz * scale * 0.6 - vec2(t * 1.3, 0.0)).r * 0.4;
	float d = length(wxz - lh_pos);
	float clear_k = smoothstep(light_r * 0.75, light_r * 1.15, d);
	float nest_k = smoothstep(10.0, 3.0, length(wxz - nest_pos));
	for (int i = 0; i < 4; i++) {
		if (holes[i].z > 0.0)
			clear_k *= smoothstep(holes[i].z * 0.55, holes[i].z * 1.2, length(wxz - holes[i].xy));
	}
	float a = smoothstep(0.42, 0.8, n) * density * clear_k + nest_k * 0.2 * n;
	vec3 c = mix(col, col * 1.6 + vec3(0.06), smoothstep(0.6, 0.85, n));
	vec2 sv = (SCREEN_UV - 0.5) * vec2(1.25, 1.6);
	float dk = dark * step(0.001, vignette);   // только на слое с виньеткой
	float vg = smoothstep(mix(0.35, 0.08, dk), mix(0.95, 0.75, dk), length(sv)) * min(vignette + dk * 0.35, 1.0);
	a = clamp(a, 0.0, 0.92);
	float out_a = a + vg * (1.0 - a);
	ALBEDO = mix(c, vec3(0.01 + dk * 0.03, 0.0, 0.03 + dk * 0.06), vg * (1.0 - a) / max(out_a, 0.001));
	ALPHA = out_a;
}
