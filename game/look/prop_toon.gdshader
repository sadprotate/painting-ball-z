// PBZ-180 (ART_DIRECTION.md §3 and §6, GEN-06; presentation.md "Environment art"): the toon material of
// set-dressing props and feature models. Colours come from the mesh's vertex colours times the
// instance colour (PropKit meshes, MultiMesh tints); the light is stepped into the same three bands as
// the terrain (toon.gdshader) with a soft rim. Vertex alpha below 1 marks foliage that sways in the
// wind (1 = rigid; the tips of blades and leaves are lowest), by up to `sway` metres. `glow` adds the
// albedo as emission (crystals, mushroom caps, lit trims).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform float band_low : hint_range(0.0, 1.0) = 0.06;
uniform float band_high : hint_range(0.0, 1.0) = 0.45;
uniform float band_mid : hint_range(0.0, 1.0) = 0.6;
uniform float band_softness : hint_range(0.0, 0.2) = 0.025;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.2;
uniform float glow : hint_range(0.0, 4.0) = 0.0;
uniform float sway = 0.0;

void vertex() {
	float bend = (1.0 - COLOR.a) * sway;
	if (bend > 0.0) {
		vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float t = TIME * 1.6 + world.x * 0.37 + world.z * 0.29;
		VERTEX.x += sin(t) * bend;
		VERTEX.z += cos(t * 0.83) * bend * 0.6;
	}
}

void fragment() {
	ALBEDO = clamp(COLOR.rgb, vec3(0.0), vec3(1.0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * rim_strength;
	EMISSION = ALBEDO * (rim * 0.5 + glow);
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float low = smoothstep(band_low - band_softness, band_low + band_softness, lit);
	float high = smoothstep(band_high - band_softness, band_high + band_softness, lit);
	float level = band_mid * low + (1.0 - band_mid) * high;
	DIFFUSE_LIGHT += LIGHT_COLOR * level / PI;
}
