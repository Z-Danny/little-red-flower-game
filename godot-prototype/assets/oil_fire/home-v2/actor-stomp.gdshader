shader_type canvas_item;

uniform vec2 foot_lift = vec2(0.0);
varying vec4 sprite_modulate;

void vertex() {
	sprite_modulate = COLOR;
}

void fragment() {
	// Match the alpha picking in oil_fire.gd. The upper body keeps its authored texture.
	float foot = mix(foot_lift.x, foot_lift.y, smoothstep(0.484, 0.524, UV.x));
	float sample_y = UV.y + foot * smoothstep(0.72, 0.96, UV.y);
	COLOR = sample_y < 1.0 ? texture(TEXTURE, vec2(UV.x, sample_y)) * sprite_modulate : vec4(0.0);
}
