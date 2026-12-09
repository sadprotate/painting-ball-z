// PBZ-180 (ART_DIRECTION.md §6 "lethal voids", GEN-06; presentation.md "Environment art"): the mist layer
// just above a generated arena's elimination floor (ArenaDressing "Void"). Seen from the edge of an
// island or a bridge it reads as a bottomless drop: slowly turning bands of the sky's horizon colour
// over its abyss colour, deeper toward the middle and fading out at the layer's rim so its edge never
// shows against the sky.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 deep_color : source_color = vec3(0.2, 0.3, 0.5);
uniform vec3 mist_color : source_color = vec3(0.8, 0.9, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.9;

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
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	// Bands turning slowly around the middle, broken up by drifting noise.
	float swirl = sin(a * 3.0 + r * 9.0 - TIME * 0.15) * 0.5 + 0.5;
	float drift = value_noise(UV * 14.0 + vec2(TIME * 0.02, -TIME * 0.015));
	float mist = smoothstep(0.35, 0.85, swirl * 0.55 + drift * 0.6);
	vec3 colour = mix(deep_color * 0.8, mist_color, mist * (0.4 + 0.6 * r));
	ALBEDO = colour;
	ALPHA = opacity * (1.0 - smoothstep(0.55, 1.0, r));
}
