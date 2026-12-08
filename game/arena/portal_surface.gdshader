// PBZ-103 (GAME.md §9.2 "Players can see through portals", PROCEDURAL_GENERATION.md §7, GEN-10,
// PERF-02; generation.md "Portal views"): the lining of a portal's pocket (an inward box behind the
// opening), drawn by PortalViews.
// - For the local camera with a live view (`live`, and the camera's layers include `live_layer`):
//   the view through the portal. Window mode: each fragment's view ray is carried to the opening
//   plane and the view, rendered by an off-axis camera whose window is the exit's opening, sampled
//   there (exact for any eye in front of the opening). Screen mode, while the eye is inside the
//   pocket: the view rendered from the eye carried through the link, sampled at the screen position.
// - Otherwise (portal cameras, whose layers lack `live_layer`, so views never recurse; or no view
//   assigned): the group's colour with a slow swirl, flat on the opening.
// A rim in the group's colour keeps every opening readable. Unshaded and without fog: the view
// already carries the fog of its whole distance (the portal camera stands that far behind the exit).
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled, depth_draw_opaque;

uniform sampler2D view_texture : source_color, filter_linear, repeat_disable;
uniform bool live = false;
uniform bool screen_mode = false;
// World to the portal's frame (opening at z = 0, front +Z, sill at y = 0).
uniform mat4 to_local;
uniform vec2 opening = vec2(2.2, 3.0);
// Extent of the opening plane the view texture covers (m), centred on the opening.
uniform vec2 window = vec2(2.2, 3.0);
uniform vec3 colour : source_color = vec3(0.6, 0.3, 1.0);
uniform float rim = 0.12;
uniform float tint = 0.12;
uniform uint live_layer = 65536u;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 swirl(vec2 q) {
	vec2 d = (q - vec2(0.0, opening.y * 0.5)) / (opening * 0.5);
	float r = length(d);
	float s = 0.5 + 0.5 * sin(atan(d.y, d.x) * 3.0 + r * 9.0 - TIME * 2.0);
	return mix(colour * 0.3, colour, s * clamp(1.0 - r * 0.45, 0.0, 1.0));
}

void fragment() {
	vec3 eye = (to_local * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 p = (to_local * vec4(world_position, 1.0)).xyz;
	// The opening-plane point on the view ray (the fragment's own place when the eye is not in front).
	vec2 q = p.xy;
	if (eye.z > 1e-4) {
		q = mix(eye.xy, p.xy, eye.z / max(eye.z - p.z, 1e-4));
	}
	float edge = min(min(q.x + opening.x * 0.5, opening.x * 0.5 - q.x), min(q.y, opening.y - q.y));
	float glow = 1.0 - smoothstep(0.0, rim, edge);
	vec3 base;
	if (live && (CAMERA_VISIBLE_LAYERS & live_layer) != 0u) {
		if (screen_mode) {
			// The eye is passing: the view continues seamlessly, no tint and no rim.
			base = texture(view_texture, SCREEN_UV).rgb;
			glow = 0.0;
		} else {
			vec2 uv = vec2(q.x / window.x + 0.5, 0.5 - (q.y - opening.y * 0.5) / window.y);
			base = mix(texture(view_texture, uv).rgb, colour, tint);
		}
	} else {
		base = swirl(q);
	}
	ALBEDO = mix(base, colour * 1.3, glow);
}
