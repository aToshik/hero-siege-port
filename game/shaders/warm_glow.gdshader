// Тёплое пятно света Маяка на земле: мягкий аддитивный круг, «безопасная» зона в сумерках.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.5, 0.22);
uniform float fade = 0.6;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float k = 1.0 - smoothstep(0.0, 1.0, r);
	ALBEDO = col * k * k * fade * 0.55;
}
