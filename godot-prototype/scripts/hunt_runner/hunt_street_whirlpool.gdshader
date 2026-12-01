shader_type canvas_item;
render_mode unshaded;

uniform sampler2D matte : filter_linear, repeat_disable;
uniform bool uses_matte = false;
uniform float opacity : hint_range(0.0, 1.0) = 0.98;
uniform float feather : hint_range(0.06, 0.95) = 0.18;

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	vec2 from_center = 2.0 * UV - vec2(1.0);
	float elliptical_edge = 1.0 - smoothstep(1.0 - feather, 1.0, length(from_center));
	float permission = uses_matte ? texture(matte, UV).a : elliptical_edge;
	COLOR = vec4(source.rgb, source.a * permission * opacity);
}
