shader_type canvas_item;
render_mode unshaded;

uniform sampler2D permission : filter_nearest, repeat_disable;
uniform sampler2D scene_tex : source_color, filter_linear, repeat_disable;
uniform vec2 art_origin;
uniform vec2 art_size;
uniform vec2 world_size;
uniform vec2 anchor = vec2(0.5, 0.9);
uniform float strength = 1.0;
uniform float drift = 0.0;
uniform float seed_offset = 0.0;
uniform float motion_seconds = 0.0;
uniform int mode = 0;

float hash(vec2 point) {
	return fract(sin(dot(point, vec2(127.1, 311.7))) * 43758.5453);
}

float noise_at(vec2 point) {
	vec2 cell = floor(point);
	vec2 part = fract(point);
	vec2 blend = part * part * (3.0 - 2.0 * part);
	float top = mix(hash(cell), hash(cell + vec2(1.0, 0.0)), blend.x);
	float bottom = mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0)), blend.x);
	return mix(top, bottom, blend.y);
}

float edge_fade(vec2 point) {
	vec2 border = min(point, 1.0 - point);
	return smoothstep(0.0, 0.10, border.x) * smoothstep(0.0, 0.07, border.y);
}

vec4 flame(vec2 point, vec2 art_uv, vec3 photo, float t, bool blue) {
	float rise = max(0.0, anchor.y - point.y);
	float flicker = noise_at(vec2(point.x * 7.0 + t * 5.7, point.y * 8.0 + t * 9.2));
	float pulse = noise_at(vec2(t * 10.0, seed_offset)) * 0.76 + flicker * 0.24;
	float center = point.x - anchor.x - 0.12 * drift * rise + (flicker - 0.5) * rise * 0.21;
	float around_source = 1.0 - smoothstep(0.24, 0.48, abs(center));
	float photo_warm = smoothstep(0.09, 0.31, photo.r - photo.b) * smoothstep(0.54, 0.9, photo.r);
	float photo_cold = smoothstep(0.06, 0.30, photo.b - photo.r) * smoothstep(0.60, 0.86, photo.b);
	// Move the existing photographic flame a few pixels near the tip. The
	// wick or burner rim stays registered to the scene at the base.
	float sway = (sin(t * 13.2 + rise * 8.5) * 0.011 + sin(t * 19.8 + rise * 4.4) * 0.004);
	sway *= smoothstep(0.02, 0.46, rise) * (blue ? 0.6 : 1.0);
	vec3 shifted = texture(scene_tex, art_uv + vec2(sway * art_size.x / world_size.x, 0.0)).rgb;
	float shifted_warm = smoothstep(0.09, 0.31, shifted.r - shifted.b) * smoothstep(0.54, 0.9, shifted.r);
	float shifted_cold = smoothstep(0.06, 0.30, shifted.b - shifted.r) * smoothstep(0.60, 0.86, shifted.b);
	float warm = max(photo_warm, shifted_warm * 0.86);
	float cold = max(photo_cold, shifted_cold * 0.86);
	float geometry = blue ? max(cold, warm * 0.38) : warm;
	float lower_bound = 1.0 - smoothstep(anchor.y + 0.015, anchor.y + 0.10, point.y);
	float activity = geometry * around_source * lower_bound;
	vec3 adjusted = clamp(mix(photo, shifted, 0.72) * mix(0.67, 1.28, pulse), 0.0, 1.0);
	if (blue) {
		float jet = (1.0 - smoothstep(0.13, 0.44, abs(center))) * (1.0 - smoothstep(0.07, 0.34 + pulse * 0.16, rise));
		jet *= smoothstep(0.0, 0.08, rise) * (0.28 + 0.50 * flicker);
		adjusted = mix(adjusted, vec3(0.29, 0.62, 1.0), jet * 0.65);
		activity = max(activity, jet * 0.6);
	}
	return vec4(adjusted, activity * 0.88);
}

vec4 smoke(vec2 point, vec3 photo, float t) {
	float rise = (anchor.y - point.y) / max(anchor.y, 0.05);
	float height = clamp(rise, 0.0, 1.0);
	float wobble = sin(height * 8.3 - t * 2.5 + seed_offset) * (0.016 + height * 0.056);
	float branch = sin(height * 14.0 - t * 4.0 + seed_offset) * height * 0.026;
	float centre = anchor.x + drift * height * 0.32 + wobble + branch;
	float width = mix(0.027, 0.185, pow(height, 0.95));
	float cross = abs(point.x - centre) / width;
	float envelope = exp(-cross * cross * 1.5);
	vec2 flow = vec2((point.x - centre) * 14.0, height * 13.0 - t * 4.3);
	float texture_mix = noise_at(flow) * 0.66 + noise_at(flow * 2.1 + vec2(9.0, t * 0.8)) * 0.34;
	float wisps = smoothstep(0.18, 0.82, texture_mix);
	float plume = smoothstep(0.0, 0.06, rise) * (1.0 - smoothstep(0.37, 1.0, rise));
	float light = dot(photo, vec3(0.21, 0.72, 0.07));
	vec3 grey = mix(vec3(0.73, 0.75, 0.74), vec3(0.41, 0.43, 0.42), smoothstep(0.49, 0.88, light));
	return vec4(grey, plume * envelope * (0.23 + 0.48 * wisps));
}

vec4 embers(vec2 point, float t) {
	vec2 offset = (point - anchor) * vec2(3.2, 3.7);
	float halo = exp(-dot(offset, offset) * 3.5);
	float texture_mix = noise_at(point * 15.0 + vec2(t * 0.72, seed_offset));
	float breathing = 0.24 + 0.47 * noise_at(vec2(t * 6.0, seed_offset));
	return vec4(mix(vec3(0.89, 0.23, 0.048), vec3(1.0, 0.67, 0.30), texture_mix), halo * texture_mix * breathing);
}

vec4 sparks(vec2 point, float t, bool fountain) {
	float elapsed = t + seed_offset;
	float core = 0.0;
	float glow = 0.0;
	for (int i = 0; i < 9; i++) {
		float slot = float(i);
		float cycle = fountain ? elapsed * 1.36 + mod(slot, 3.0) * 0.037 : elapsed * 0.51 + slot * 0.287;
		float age = fract(cycle);
		float event_id = floor(cycle);
		float random_x = hash(vec2(slot + 9.0, event_id + 2.0));
		float random_y = hash(vec2(slot + 7.0, event_id + 8.0));
		float life = fountain ? 0.72 : 0.31;
		float travel = min(age / life, 1.0);
		float enabled = fountain ? 1.0 : step(0.48, random_y);
		float alpha = enabled * smoothstep(0.0, 0.026, age) * (1.0 - smoothstep(life * 0.30, life, age));
		float amplitude = mix(0.24, 0.88, random_y);
		vec2 at = anchor + vec2((random_x - 0.5) * travel * (fountain ? 0.71 : 0.60) + drift * travel * 0.2,
			-travel * amplitude + travel * travel * (fountain ? 0.16 : 0.12));
		vec2 pixel = (point - at) * art_size;
		float length_px = fountain ? 5.0 + 8.0 * (1.0 - travel) : 3.0 + 3.0 * (1.0 - travel);
		vec2 tail = vec2(pixel.x, pixel.y - length_px * 0.28);
		float trace = dot(tail / vec2(fountain ? 1.55 : 1.10, length_px), tail / vec2(fountain ? 1.55 : 1.10, length_px));
		core = max(core, alpha * exp(-trace * 1.9));
		glow = max(glow, alpha * exp(-dot(pixel, pixel) / (fountain ? 28.0 : 15.0)));
	}
	return vec4(mix(vec3(1.0, 0.32, 0.09), vec3(1.0, 0.95, 0.68), core), clamp(core + 0.45 * glow, 0.0, 1.0));
}

void fragment() {
	vec2 art_uv = (art_origin + UV * art_size) / world_size;
	float allowed = texture(permission, art_uv).r;
	vec3 photo = texture(scene_tex, art_uv).rgb;
	vec4 overlay;
	if (mode == 0 || mode == 1) {
		overlay = flame(UV, art_uv, photo, motion_seconds, mode == 1);
	} else if (mode == 2) {
		overlay = smoke(UV, photo, motion_seconds);
	} else if (mode == 3) {
		overlay = embers(UV, motion_seconds);
	} else {
		overlay = sparks(UV, motion_seconds, mode == 5);
	}
	COLOR = vec4(overlay.rgb, overlay.a * allowed * edge_fade(UV) * strength);
}
