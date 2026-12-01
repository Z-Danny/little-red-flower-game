shader_type canvas_item;

void fragment() {
	vec2 wood_point = abs((UV - vec2(0.5, 0.495)) * vec2(540.0, 131.0));
	vec2 corner = wood_point - vec2(258.0, 51.0) + 16.0;
	float distance_to_wood = length(max(corner, vec2(0.0))) + min(max(corner.x, corner.y), 0.0) - 16.0;
	float inside_wood = 1.0 - smoothstep(-1.0, 2.0, distance_to_wood);

	vec3 luma_weights = vec3(0.2126, 0.7152, 0.0722);
	float source_luma = dot(texture(TEXTURE, UV).rgb, luma_weights);
	float luma = dot(COLOR.rgb, luma_weights);
	// The embossed trim keeps its highlights in grayscale.
	float trim_highlight = smoothstep(0.41, 0.52, source_luma);
	float trim_gray = clamp(luma * 1.08 + 0.012, 0.0, 1.0);
	float wood_gray = clamp(0.46 + (luma - 0.25) * 0.43, 0.40, 0.49);
	COLOR.rgb = vec3(mix(trim_gray, wood_gray, inside_wood * (1.0 - trim_highlight)));
}
