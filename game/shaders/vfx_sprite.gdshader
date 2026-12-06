// Спрайт эффекта умения (CC0-текстуры из assets/vfx): аддитивный, без света и тумана.
// billboard = 1 — всегда лицом к камере (вспышки, звёзды); 0 — лежит как есть (руны, ожоги, лучи).
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 col : source_color = vec3(1.0);
uniform float fade = 1.0;
uniform float boost = 1.6;
uniform bool billboard = false;
uniform float rot = 0.0;   // поворот спрайта-billboard в плоскости экрана
void vertex() {
	if (billboard) {
		float c = cos(rot), sn = sin(rot);
		VERTEX.xy = vec2(c * VERTEX.x - sn * VERTEX.y, sn * VERTEX.x + c * VERTEX.y);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	}
}
void fragment() {
	float a = texture(tex, UV).a;
	ALBEDO = col * a * fade * boost;
}
