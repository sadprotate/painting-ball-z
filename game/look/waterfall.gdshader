// PBZ-125 (ART_DIRECTION.md §8 "falling waterfalls"; presentation.md "Main-menu scene"): a waterfall
// ribbon hanging from a floating island's rim (a QuadMesh: UV.y 0 at the lip, 1 at the bottom). Bright
// streaks run down it, a foamy lip sits at the top, its sides are soft, and it thins out into spray
// toward the bottom so it never ends in a hard edge.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 water_color : source_color = vec3(0.35, 0.75, 1.0);
uniform vec3 foam_color : source_color = vec3(0.95, 1.0, 1.0);
uniform float speed = 1.3;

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
	float x = UV.x;
	float v = UV.y;
	float streaks = value_noise(vec2(x * 9.0, v * 5.0 - TIME * speed * 2.5));
	streaks = smoothstep(0.45, 0.85, streaks * 0.7 + value_noise(vec2(x * 23.0, v * 9.0 - TIME * speed * 4.0)) * 0.4);
	float lip = 1.0 - smoothstep(0.0, 0.06, v);
	float sides = smoothstep(0.0, 0.18, x) * smoothstep(0.0, 0.18, 1.0 - x);
	float spray = 1.0 - smoothstep(0.55, 1.0, v);
	ALBEDO = mix(water_color, foam_color, max(streaks * 0.8, lip));
	ALPHA = clamp(sides * spray * (0.55 + streaks * 0.35 + lip * 0.3), 0.0, 1.0);
}
