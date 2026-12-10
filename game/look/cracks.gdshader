// PBZ-180 (ART_DIRECTION.md §6 "moving and collapsing platforms", GEN-06; presentation.md "Environment
// art"): the crack overlay on a collapsing bridge's tiles: dark jagged lines over the tile's top, so
// the bridge reads as crumbling before anyone steps on it. `seed` varies the pattern per tile.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 crack_color : source_color = vec4(0.12, 0.08, 0.06, 0.85);
uniform float seed = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 p = UV * 4.0 + seed * 13.7;
	float n = value_noise(p) * 0.65 + value_noise(p * 2.6) * 0.35;
	float line = 1.0 - smoothstep(0.0, 0.035, abs(n - 0.5));
	float edge = 1.0 - smoothstep(0.0, 0.06, min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y)));
	ALBEDO = crack_color.rgb;
	ALPHA = crack_color.a * max(line, edge * 0.6);
	ROUGHNESS = 1.0;
}
