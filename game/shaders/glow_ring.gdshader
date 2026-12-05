// Кольцо вспышки / телепорта: аддитивный диск с ярким краем.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.9, 0.55);
uniform float fade = 1.0;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float ring = smoothstep(0.7, 0.97, r) * (1.0 - smoothstep(0.97, 1.0, r));
	float fill = (1.0 - r) * 0.25;
	ALBEDO = col * (ring * 1.6 + max(fill, 0.0)) * fade;
}
