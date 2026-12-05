// Луч Маяка: аддитивный конус, гаснет к концу.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.86, 0.5);
uniform float strength = 0.5;
varying float along;
void vertex() { along = UV.y; }
void fragment() {
	float edge = 1.0 - abs(UV.x - 0.5) * 2.0;
	ALBEDO = col * strength * (1.0 - along) * smoothstep(0.0, 0.6, edge);
}
