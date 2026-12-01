shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	float enamel_mask = smoothstep(0.006, 0.055, art.g - art.r);
	vec3 red_brown = mix(vec3(0.29, 0.054, 0.047), vec3(0.54, 0.059, 0.059), smoothstep(0.07, 0.30, art.g));
	red_brown = mix(red_brown, vec3(0.61, 0.091, 0.081), smoothstep(0.32, 0.68, art.g));
	red_brown = mix(red_brown, vec3(0.83, 0.32, 0.23), smoothstep(0.64, 0.98, art.g));
	COLOR = tint * vec4(mix(art.rgb, red_brown, enamel_mask), art.a);
}
