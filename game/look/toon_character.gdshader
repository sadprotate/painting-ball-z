// PBZ-133 (ART_DIRECTION.md §3-§5, UI-06): cel material of characters and equipment. One flat
// colour (`skin_color`, the uniform CharacterRig.tint_material sets for team and player colours),
// the three light bands of the arena toon material (toon.gdshader) with ambient-tinted shadows, a
// soft rim, an optional hard cel highlight (`gloss`: helmets, lenses, metal) and an optional glow
// (`emission_*`: light strips of high equipment tiers). No textures: shapes come from the meshes.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec3 skin_color : source_color = vec3(0.8);

group_uniforms light;
uniform float band_low : hint_range(0.0, 1.0) = 0.06;
uniform float band_high : hint_range(0.0, 1.0) = 0.45;
uniform float band_mid : hint_range(0.0, 1.0) = 0.62;
uniform float band_softness : hint_range(0.0, 0.2) = 0.03;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.25;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;
// 0 = no highlight; toward 1 = a larger highlight spot.
uniform float gloss : hint_range(0.0, 1.0) = 0.0;
uniform float gloss_strength : hint_range(0.0, 2.0) = 0.6;

group_uniforms glow;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_strength : hint_range(0.0, 4.0) = 0.0;

void fragment() {
	ALBEDO = clamp(skin_color, vec3(0.0), vec3(1.0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power) * rim_strength;
	EMISSION = ALBEDO * rim * 0.5 + emission_color * emission_strength;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float low = smoothstep(band_low - band_softness, band_low + band_softness, lit);
	float high = smoothstep(band_high - band_softness, band_high + band_softness, lit);
	float level = band_mid * low + (1.0 - band_mid) * high;
	DIFFUSE_LIGHT += LIGHT_COLOR * level / PI;
	if (gloss > 0.0) {
		float facing = clamp(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0, 1.0);
		float edge = 1.0 - gloss * 0.08;
		SPECULAR_LIGHT += LIGHT_COLOR * gloss_strength * smoothstep(edge - 0.004, edge + 0.004, facing) * ATTENUATION;
	}
}
