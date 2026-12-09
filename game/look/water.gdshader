// PBZ-180 (ART_DIRECTION.md §6 "ice, water", GEN-06; presentation.md "Environment art"): the toon water of
// basins. Translucent blue, lighter where drifting noise lifts it, with bright ripple lines moving
// across it and a band of foam along the basin's edges (`size`: the surface's metres, so the band
// keeps its width on every basin). Glossy with a toon specular.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_toon;

uniform vec3 deep_color : source_color = vec3(0.12, 0.45, 0.85);
uniform vec3 shallow_color : source_color = vec3(0.35, 0.8, 1.0);
uniform vec3 foam_color : source_color = vec3(0.95, 1.0, 1.0);
uniform vec2 size = vec2(6.0, 6.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.7;

varying vec3 world_position;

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

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 w = world_position.xz;
	float drift = value_noise(w * 0.35 + vec2(TIME * 0.08, TIME * 0.05));
	float ripple = sin(w.x * 1.4 + w.y * 0.6 + TIME * 1.3 + drift * 5.0);
	float lines = smoothstep(0.86, 0.97, ripple);
	vec2 edge2 = min(UV, 1.0 - UV) * size;
	float edge = min(edge2.x, edge2.y) + (value_noise(w * 2.0 + TIME * 0.3) - 0.5) * 0.15;
	float foam = 1.0 - smoothstep(0.12, 0.32, edge);
	vec3 colour = mix(deep_color, shallow_color, drift * 0.7);
	colour = mix(colour, foam_color, max(foam, lines * 0.55));
	ALBEDO = colour;
	ALPHA = clamp(opacity + foam * 0.25 + lines * 0.15, 0.0, 1.0);
	ROUGHNESS = 0.15;
	SPECULAR = 0.6;
	EMISSION = colour * 0.08;
}
