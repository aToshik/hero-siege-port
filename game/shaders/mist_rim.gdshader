// Наложение на тварей Мглы: фиолетовая кайма и вспышка при попадании.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform vec3 rim_col : source_color = vec3(0.65, 0.25, 1.0);
uniform float rim_power = 3.0;
uniform float flash = 0.0;
void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	ALBEDO = rim_col * f * 0.45 + vec3(1.0, 0.95, 0.9) * flash * 0.6;
}
