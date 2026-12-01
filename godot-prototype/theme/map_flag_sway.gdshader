shader_type canvas_item;
// Waves a small painted flag in place. The pole is on the region's left edge.

uniform vec4 region;
uniform float amplitude = 0.07;
uniform float speed = 3.2;

void fragment() {
	vec2 local = (UV - region.xy) / region.zw;
	float lift = sin(TIME * speed - local.x * 7.0) * amplitude * local.x;
	vec2 uv = clamp(UV + vec2(0.0, lift * region.w), region.xy, region.xy + region.zw);
	COLOR = texture(TEXTURE, uv);
}
