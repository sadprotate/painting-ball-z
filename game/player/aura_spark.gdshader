// PBZ-132 (presentation.md "Power auras"): an aura sparkle: a four-pointed star with a round core,
// facing the camera, in the particle's colour. Additive, unshaded, no depth write, no texture.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float star = max(0.0, 1.0 - (p.x * 5.0 + p.y)) + max(0.0, 1.0 - (p.y * 5.0 + p.x));
	float core = max(0.0, 1.0 - length(p) * 2.5);
	ALBEDO = COLOR.rgb;
	ALPHA = clamp((star + core) * COLOR.a, 0.0, 1.0);
}
