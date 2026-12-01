shader_type canvas_item;
render_mode unshaded;

uniform vec2 scene_fraction = vec2(1.0);
uniform vec2 scene_center = vec2(0.5);
uniform bool reflect_edges = false;
uniform sampler2D scene_video : filter_linear, repeat_disable;
uniform bool video_ready = false;
uniform vec4 rain_window_left;
uniform vec4 rain_window_right;
uniform bool storm_enabled = false;
uniform float lamp_level = 0.72;
uniform float storm_flash = 0.0;
uniform sampler2D door_leaf : filter_linear, repeat_disable;
uniform sampler2D door_opening : filter_linear, repeat_disable;
uniform vec4 door_bounds;
uniform float door_angle = 0.0;

float pane_mask(vec2 uv, vec4 bounds) {
	vec2 inside = min(uv - bounds.xy, bounds.zw - uv);
	return smoothstep(0.0, 0.004, min(inside.x, inside.y));
}

float line_distance(vec2 p, vec2 a, vec2 b) {
	vec2 segment = b - a;
	float t = clamp(dot(p - a, segment) / dot(segment, segment), 0.0, 1.0);
	return length(p - a - segment * t);
}

vec3 wind_door(vec3 base, vec2 uv) {
	vec2 span = door_bounds.zw - door_bounds.xy;
	vec2 opening_uv = (uv - door_bounds.xy) / span;
	float blend = smoothstep(0.0, 0.07, door_angle);
	base = mix(base, texture(door_opening, opening_uv).rgb, blend * pane_mask(uv, door_bounds));

	// Invert the perspective swing around the right jamb. At the hinge the depth stays fixed.
	float swing = sin(door_angle);
	float depth_scale = 0.25 * swing;
	float width = span.x * cos(door_angle);
	float free_side = (door_bounds.z - uv.x) / max(0.001, width - (uv.x - 0.5) * depth_scale);
	float depth = 1.0 - free_side * depth_scale;
	float start = door_bounds.y + 0.0018 * free_side;
	float end = door_bounds.w - 0.0012 * free_side;
	vec2 leaf_uv = vec2(1.0 - free_side, (0.5 + (uv.y - 0.5) * depth - start) / max(0.001, end - start));
	float edge = pane_mask(leaf_uv, vec4(0.0, 0.0, 1.0, 1.0));
	float lip = (1.0 - smoothstep(0.020, 0.034, free_side - 1.0)) * step(1.0, free_side);
	lip *= smoothstep(0.0, 0.006, leaf_uv.y) * (1.0 - smoothstep(0.994, 1.0, leaf_uv.y));
	base = mix(base, vec3(0.14, 0.16, 0.17), lip * blend);
	return mix(base, texture(door_leaf, leaf_uv).rgb * (1.0 - 0.10 * swing), edge * blend);
}

vec3 storm_grade(vec3 base, vec2 uv, float left, float glass) {
	vec2 lamp_pool = (uv - vec2(0.355, 0.445)) / vec2(0.33, 0.32);
	vec2 lamp_shade = (uv - vec2(0.350, 0.391)) / vec2(0.067, 0.047);
	float pool = exp(-2.6 * dot(lamp_pool, lamp_pool));
	float shade = exp(-3.2 * dot(lamp_shade, lamp_shade));
	vec3 indoor = base * mix(vec3(0.41, 0.48, 0.68), vec3(0.96, 0.95, 1.0), lamp_level);
	indoor += vec3(0.96, 0.48, 0.17) * lamp_level * (0.38 * pool + 0.35 * shade);
	float window_spill = max(1.0 - smoothstep(0.0, 0.46, uv.x), 0.55 * (1.0 - smoothstep(0.0, 0.35, abs(uv.x - 0.58))));
	indoor += vec3(0.19, 0.27, 0.43) * storm_flash * window_spill;

	vec3 outdoor = base * vec3(0.91, 0.97, 1.05);
	outdoor += vec3(0.28, 0.40, 0.63) * storm_flash;
	if (storm_flash > 0.0 && left > 0.0) {
		vec2 point = (uv - rain_window_left.xy) / (rain_window_left.zw - rain_window_left.xy);
		float shaft = line_distance(point, vec2(0.67, 0.02), vec2(0.34, 0.34));
		shaft = min(shaft, line_distance(point, vec2(0.34, 0.34), vec2(0.56, 0.41)));
		shaft = min(shaft, line_distance(point, vec2(0.56, 0.41), vec2(0.23, 0.73)));
		shaft = min(shaft, line_distance(point, vec2(0.23, 0.73), vec2(0.37, 0.76)));
		shaft = min(shaft, line_distance(point, vec2(0.37, 0.76), vec2(0.16, 0.96)));
		float branch = min(line_distance(point, vec2(0.56, 0.41), vec2(0.69, 0.56)), line_distance(point, vec2(0.69, 0.56), vec2(0.82, 0.61)));
		float core = max(1.0 - smoothstep(0.007, 0.021, shaft), 0.72 * (1.0 - smoothstep(0.003, 0.016, branch)));
		float halo = 1.0 - smoothstep(0.012, 0.09, min(shaft, branch));
		outdoor += vec3(0.39, 0.61, 0.95) * storm_flash * (0.96 * core + 0.35 * halo) * left;
	}
	return mix(indoor, outdoor, glass);
}

void fragment() {
	vec2 centered = (UV - scene_center) / scene_fraction + vec2(0.5);
	// Use the painted edges to fill the extra space around the centered scene.
	if (reflect_edges) {
		centered = vec2(1.0) - abs(vec2(1.0) - mod(centered, vec2(2.0)));
	}
	vec2 uv = clamp(centered, TEXTURE_PIXEL_SIZE * 0.5, vec2(1.0) - TEXTURE_PIXEL_SIZE * 0.5);
	COLOR = texture(TEXTURE, uv);
	float left = pane_mask(uv, rain_window_left);
	float glass = max(left, pane_mask(uv, rain_window_right));
	if (video_ready) {
		COLOR = mix(COLOR, texture(scene_video, uv), glass);
	}
	if (door_angle > 0.0 && uv.x > door_bounds.x - 0.02 && uv.x < door_bounds.z + 0.008 && uv.y > door_bounds.y - 0.065 && uv.y < door_bounds.w + 0.045) {
		COLOR.rgb = wind_door(COLOR.rgb, uv);
	}
	if (storm_enabled) {
		COLOR.rgb = storm_grade(COLOR.rgb, uv, left, glass);
	}
}
