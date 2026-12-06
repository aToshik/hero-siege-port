// Столб света / ударная стена: открытый цилиндр, аддитивный, ярче у земли и в середине (объём без частиц).
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D streak : source_color, filter_linear, repeat_enable;
uniform vec3 col : source_color = vec3(1.0);
uniform float fade = 1.0;
uniform float boost = 2.4;
uniform float scroll = 1.0;   // скорость бега полос вверх
uniform float soft = 1.5;     // степень спада к верху
void fragment() {
	float up = pow(clamp(UV.y, 0.0, 1.0), soft);              // у CylinderMesh v = 0 сверху, 1 снизу
	up *= smoothstep(1.0, 0.82, UV.y);                         // у самой земли гаснет: без жёсткого края-эллипса
	float rim = pow(abs(dot(NORMAL, VIEW)), 1.2);               // середина ярче краёв — читается как объём
	float s = texture(streak, vec2(UV.x * 3.0, UV.y * 0.6 + TIME * scroll)).a;
	ALBEDO = col * up * (0.35 + 0.65 * rim) * (0.55 + 0.9 * s) * fade * boost;
}
