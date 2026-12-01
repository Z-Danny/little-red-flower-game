shader_type canvas_item;
render_mode blend_premul_alpha;

uniform sampler2D shadow_mask : filter_linear, repeat_disable;

void fragment() {
	vec4 title = COLOR;
	float cycle = mod(TIME, 4.6);
	float phase = mix(-0.34, 1.56, clamp((cycle - 0.8) / 1.5, 0.0, 1.0));
	float position = UV.x + (1.0 - UV.y) * 0.24;
	float glint = 1.0 - smoothstep(0.012, 0.16, abs(position - phase));
	float strength = glint * 0.64 * smoothstep(0.10, 0.80, title.a);
	vec3 lettering = mix(title.rgb, vec3(1.0, 0.955, 0.78), strength);
	vec2 shadow_uv = UV - vec2(0.0, 14.0) * TEXTURE_PIXEL_SIZE;
	float shadow = texture(shadow_mask, shadow_uv).r * 0.8 * (1.0 - title.a);
	COLOR = vec4(lettering * title.a + vec3(0.14, 0.085, 0.045) * shadow, title.a + shadow);
}
