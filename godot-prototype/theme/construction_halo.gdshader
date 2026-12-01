shader_type canvas_item;
render_mode blend_premul_alpha;

uniform bool animate_halo = true;
const float revolution_seconds = 2.0;

void fragment() {
	// Fit the halo to the same 576 × 600 artwork as the centered TextureButton.
	const float art_aspect = 576.0 / 600.0;
	vec2 bounds = vec2(fwidth(UV.y) / fwidth(UV.x), 1.0);
	vec2 art_size = min(bounds, bounds.yx * vec2(art_aspect, 1.0 / art_aspect));
	vec2 art_uv = 0.5 + (UV - 0.5) * bounds * 1.2 / art_size;
	vec2 ring = (art_uv - vec2(0.498, 0.482)) * vec2(art_aspect, 1.0);
	float radius = length(ring);
	float angle = atan(ring.y, ring.x);
	float phase = mod(TIME, revolution_seconds) * TAU / revolution_seconds;
	float trail = mod(phase - angle + PI, TAU) - PI;
	float sweep = smoothstep(-0.45, 0.0, trail) * (1.0 - smoothstep(0.03, 1.65, trail));
	float flow = animate_halo ? sweep : 0.0;
	// The caption overlaps the lower rim in the artwork.
	float rim_visibility = 1.0 - smoothstep(0.74, 0.84, art_uv.y);

	float distance_from_rim = abs(radius - 0.453);
	float brown = (1.0 - smoothstep(0.011, 0.083, distance_from_rim)) * 0.54 * rim_visibility;
	float ember = (1.0 - smoothstep(0.004, 0.055, distance_from_rim)) * mix(0.24, 0.90, flow) * rim_visibility;
	vec4 glow = vec4(vec3(0.36, 0.15, 0.095) * brown, brown);
	vec3 ember_color = mix(vec3(0.58, 0.18, 0.12), vec3(0.96, 0.38, 0.26), flow);
	COLOR = vec4(ember_color * ember, ember) + glow * (1.0 - ember);
}
