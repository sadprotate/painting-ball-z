shader_type spatial;
// PBZ-137 (GAME.md §4.1 "visible projectiles", GEN-16; presentation.md "Paint trails and splats"): the
// streak behind one paintball in flight. Each MultiMesh instance (PaintballView trails) is a unit quad
// whose basis Y spans the trail from its tail (-Y) to the ball (+Y); the vertex stage turns the quad
// about that axis to face the camera, tapering it toward the tail. Unshaded: a bright, readable line
// in the paint colour (COLOR), fading toward the tail and at its sides.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float width = 0.04;

void vertex() {
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 axis = (MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 to_camera = INV_VIEW_MATRIX[3].xyz - center;
	vec3 side = cross(axis, to_camera);
	if (dot(side, side) < 1e-10) {
		side = cross(axis, vec3(0.0, 1.0, 0.0));
	}
	if (dot(side, side) < 1e-10) {
		side = vec3(1.0, 0.0, 0.0);
	}
	float head = VERTEX.y + 0.5; // 0 at the tail, 1 at the ball
	vec3 world = center + axis * VERTEX.y + normalize(side) * VERTEX.x * width * mix(0.25, 1.0, head);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float along = 1.0 - UV.y; // QuadMesh: UV.y 0 at +Y (the ball)
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = mix(COLOR.rgb, vec3(1.0), 0.25 * along);
	ALPHA = COLOR.a * pow(along, 1.4) * smoothstep(0.0, 0.6, across);
}
