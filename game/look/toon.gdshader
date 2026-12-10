// PBZ-083 (ART_DIRECTION.md §3 and §6, GEN-06; presentation.md "Rendering foundation"): the shared
// toon material of generated arenas. Stepped light (three bands with soft edges: shade, mid, lit),
// shadows tinted by the environment's ambient colour, a soft rim, and procedural world-space detail
// (generated meshes carry no UVs): top and side colours split by the face normal, large colour
// patches, fine speckle, horizontal strata on sides and running-bond block lines for masonry.
// Every parameter comes from the biome profile (BiomeLooks); the defaults below are neutral.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

group_uniforms colours;
uniform vec3 top_color : source_color = vec3(0.6);
uniform vec3 side_color : source_color = vec3(0.5);
// Faces whose normal points up more than this (normal.y) take the top colour.
uniform float top_threshold : hint_range(0.0, 1.0) = 0.6;
uniform float top_blend : hint_range(0.0, 0.5) = 0.06;

group_uniforms light;
// Light bands: below band_low only ambient, between the bands band_mid of the light, above band_high all of it.
uniform float band_low : hint_range(0.0, 1.0) = 0.06;
uniform float band_high : hint_range(0.0, 1.0) = 0.45;
uniform float band_mid : hint_range(0.0, 1.0) = 0.6;
uniform float band_softness : hint_range(0.0, 0.2) = 0.025;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.15;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;

group_uniforms detail;
uniform float patch_scale = 0.05;
uniform float patch_strength : hint_range(0.0, 0.5) = 0.1;
uniform float speckle_scale = 6.0;
uniform float speckle_strength : hint_range(0.0, 0.5) = 0.05;
uniform float strata_spacing = 0.9;
uniform float strata_strength : hint_range(0.0, 0.6) = 0.0;
// Block lines (metres; 0 = none): running bond on every face, darkened by tile_strength.
uniform float tile_size = 0.0;
uniform float tile_line = 0.05;
uniform float tile_strength : hint_range(0.0, 1.0) = 0.0;
// Static glints on top faces (snow, ice): share of glinting cells, 0–1.
uniform float sparkle : hint_range(0.0, 1.0) = 0.0;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_strength : hint_range(0.0, 4.0) = 0.0;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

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

// Planar coordinates on the face's dominant axis (faces are flat, so no blending is needed).
vec2 face_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y >= a.x && a.y >= a.z) {
		return p.xz;
	}
	if (a.x >= a.z) {
		return vec2(p.z, p.y);
	}
	return vec2(p.x, p.y);
}

// 1 on the mortar lines of a running-bond block pattern of `size` metres (half-height rows).
float block_lines(vec2 uv, float size, float line) {
	vec2 g = uv / vec2(size, size * 0.5);
	g.x += mod(floor(g.y), 2.0) * 0.5;
	vec2 f = fract(g);
	vec2 d = min(f, 1.0 - f) * vec2(size, size * 0.5);
	return 1.0 - smoothstep(line * 0.5, line, min(d.x, d.y));
}

void fragment() {
	vec3 n = normalize(world_normal);
	float top = smoothstep(top_threshold - top_blend, top_threshold + top_blend, n.y);
	vec3 base = mix(side_color, top_color, top);
	float patches = value_noise(world_position.xz * patch_scale) * 0.65 + value_noise(world_position.xz * patch_scale * 2.7 + 17.0) * 0.35;
	base *= 1.0 + (patches - 0.5) * 2.0 * patch_strength;
	vec2 uv = face_uv(world_position, n);
	base *= 1.0 + (value_noise(uv * speckle_scale) - 0.5) * 2.0 * speckle_strength;
	if (strata_strength > 0.0) {
		float wobble = value_noise(world_position.xz * 0.15) * 0.6;
		float band = step(0.5, fract(world_position.y / strata_spacing + wobble)) * 2.0 - 1.0;
		base *= 1.0 - band * strata_strength * 0.5 * (1.0 - top);
	}
	if (tile_size > 0.0) {
		base *= 1.0 - tile_strength * block_lines(uv, tile_size, tile_line);
	}
	ALBEDO = clamp(base, vec3(0.0), vec3(1.0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power) * rim_strength;
	vec3 glow = ALBEDO * rim * 0.5 + emission_color * emission_strength;
	if (sparkle > 0.0) {
		float cell = hash12(floor(uv * 7.0) + 3.0);
		glow += vec3(step(1.0 - sparkle * 0.05, cell) * top * 0.8);
	}
	EMISSION = glow;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float low = smoothstep(band_low - band_softness, band_low + band_softness, lit);
	float high = smoothstep(band_high - band_softness, band_high + band_softness, lit);
	float level = band_mid * low + (1.0 - band_mid) * high;
	DIFFUSE_LIGHT += LIGHT_COLOR * level / PI;
}
