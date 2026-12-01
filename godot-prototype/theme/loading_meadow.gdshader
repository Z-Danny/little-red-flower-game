shader_type canvas_item;
render_mode unshaded;

uniform sampler2D flower_mark : filter_linear_mipmap, repeat_disable;
varying vec2 layout_position;

void vertex() {
	layout_position = VERTEX;
}

void fragment() {
	vec3 green = mix(vec3(0.19, 0.33, 0.25), vec3(0.064, 0.16, 0.13), smoothstep(0.0, 1.0, UV.y));
	vec2 light_offset = (UV - vec2(0.5, 0.44)) * vec2(1.5, 1.0);
	float light = exp(-7.0 * dot(light_offset, light_offset));
	green = mix(green, vec3(0.37, 0.43, 0.25), light * 0.63);

	vec2 lattice = layout_position / 108.0;
	lattice.x += mod(floor(lattice.y), 2.0) * 0.5;
	vec2 stamp = (fract(lattice) - 0.5) * 2.65 + 0.5;
	float inside_stamp = step(0.0, stamp.x) * step(stamp.x, 1.0) * step(0.0, stamp.y) * step(stamp.y, 1.0);
	float pattern = texture(flower_mark, clamp(stamp, 0.0, 1.0)).a * inside_stamp;
	green = mix(green, vec3(0.67, 0.65, 0.36), pattern * mix(0.15, 0.055, light));
	COLOR = vec4(green, 1.0);
}
