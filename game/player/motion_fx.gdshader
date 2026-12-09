// PBZ-134 (presentation.md "Animation and movement effects"): particles of movement and combat
// effects in the particle's colour (COLOR: colour ramp over the lifetime, alpha fades).
// mode 0: a soft cel puff facing the camera (dust, paint blobs, muzzle puffs) with a lighter core;
// mode 1: a streak along the particle's Y axis (aligned to its velocity), turned toward the camera
// about that axis, fading toward its tail (dodge, speed and air lines). Unshaded, no depth write.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform int mode = 0;
uniform float softness : hint_range(0.01, 1.0) = 0.3;

void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	if (mode == 0) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(scale.x, 0.0, 0.0, 0.0), vec4(0.0, scale.y, 0.0, 0.0),
			vec4(0.0, 0.0, scale.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	} else {
		vec3 axis = normalize(MODEL_MATRIX[1].xyz);
		vec3 to_camera = normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
		vec3 side = cross(axis, to_camera);
		side = length(side) > 0.001 ? normalize(side) : normalize(MODEL_MATRIX[0].xyz);
		vec3 facing = cross(side, axis);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(side * scale.x, 0.0), vec4(axis * scale.y, 0.0), vec4(facing, 0.0), MODEL_MATRIX[3]);
	}
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float alpha;
	if (mode == 0) {
		float d = length(p);
		alpha = 1.0 - smoothstep(1.0 - softness, 1.0, d);
		ALBEDO = mix(COLOR.rgb, vec3(1.0), (1.0 - smoothstep(0.3, 0.42, d)) * 0.3);
	} else {
		float across = 1.0 - smoothstep(0.15, 1.0, abs(p.x));
		float along = clamp(1.0 - UV.y, 0.0, 1.0);  // UV.y = 0 at the head (+Y), 1 at the tail
		alpha = across * along * along;
		ALBEDO = COLOR.rgb;
	}
	ALPHA = clamp(alpha * COLOR.a, 0.0, 1.0);
}
