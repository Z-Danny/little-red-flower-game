shader_type canvas_item;
// Greys out the painted buildings of locked map stations with soft edges.

const int MAX_AREAS = 12;
uniform vec4 areas[MAX_AREAS];
uniform float locked[MAX_AREAS];
uniform int area_count = 0;
uniform vec2 feather = vec2(0.035, 0.014);

float band(float value, float low, float high, float soft) {
	return smoothstep(low, low + soft, value) * (1.0 - smoothstep(high - soft, high, value));
}

void fragment() {
	vec4 color = texture(TEXTURE, UV);
	float mask = 0.0;
	for (int i = 0; i < MAX_AREAS; i++) {
		if (i >= area_count) {
			break;
		}
		vec4 a = areas[i];
		float inside = band(UV.x, a.x, a.x + a.z, feather.x) * band(UV.y, a.y, a.y + a.w, feather.y);
		mask = max(mask, inside * locked[i]);
	}
	float grey = dot(color.rgb, vec3(0.299, 0.587, 0.114));
	vec3 muted = mix(vec3(grey), vec3(0.90, 0.89, 0.86), 0.22);
	COLOR = vec4(muted, color.a * mask * 0.94);
}
