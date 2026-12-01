shader_type canvas_item;
render_mode unshaded;

uniform float revealed : hint_range(0.0, 4.0) = 1.0;
uniform vec3 split_left = vec3(0.255, 0.481, 0.772);
uniform vec3 split_right = vec3(0.201, 0.529, 0.712);

void fragment() {
	float first = mix(split_left.x, split_right.x, UV.x);
	float second = mix(split_left.y, split_right.y, UV.x);
	float third = mix(split_left.z, split_right.z, UV.x);
	float panel = step(first, UV.y) + step(second, UV.y) + step(third, UV.y);
	float column = mix(UV.x, 1.0 - UV.x, mod(panel, 2.0));
	float amount = clamp(revealed - panel, 0.0, 1.0);
	float chapter_line = min(abs(UV.y - first), min(abs(UV.y - second), abs(UV.y - third)));
	float hatch = 0.90 - 0.024 * step(0.84, fract((UV.x + UV.y * 1.5) * 55.0));
	hatch -= (1.0 - step(0.0016, chapter_line)) * 0.075;
	float exposed = step(column, amount) * step(0.0001, amount);
	float ink = dot(COLOR.rgb, vec3(0.2126, 0.7152, 0.0722));
	COLOR = vec4(vec3(mix(hatch, ink, exposed)), COLOR.a);
}
