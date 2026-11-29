shader_type canvas_item;
render_mode unshaded, blend_add;

uniform sampler2D id_mask : filter_nearest, repeat_disable;
uniform vec2 art_origin;
uniform vec2 art_size;
uniform vec2 world_size;

void fragment() {
	vec2 art_uv = (art_origin + UV * art_size) / world_size;
	vec4 evidence = texture(id_mask, art_uv);
	float target = step(0.5, evidence.a) * step(0.5 / 255.0, max(evidence.r, max(evidence.g, evidence.b)));
	float brightness = dot(texture(TEXTURE, UV).rgb, vec3(0.2126, 0.7152, 0.0722));
	// The video is a grayscale light pass. Its black matte adds no light.
	float sunlight = max(0.0, brightness - 0.016) * 0.42 * (1.0 - target);
	COLOR = vec4(1.0, 0.85, 0.58, sunlight);
}
