// Башня Маяка: белые и красные полосы по высоте, мягкий рисованный свет.
shader_type spatial;
uniform vec3 white : source_color = vec3(0.93, 0.9, 0.84);
uniform vec3 red : source_color = vec3(0.72, 0.16, 0.13);
uniform float band = 1.6;
varying float h;
void vertex() { h = VERTEX.y; }
void fragment() {
	float s = step(0.5, fract(h / band + 0.25));
	ALBEDO = mix(white, red, s);
	ROUGHNESS = 0.8;
}
