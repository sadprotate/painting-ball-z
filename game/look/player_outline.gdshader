// PBZ-143 (GAME.md §13, ART_DIRECTION.md §4, UI-06): the thin glow in the player's colour around
// other players' characters (PlayerOutline). An inverted hull drawn as the material overlay of each
// character mesh: its back faces, pushed outward along the projected normal by a constant number of
// screen pixels (`width_px` at the 648-pixel interface height, so the same share of the screen at
// any resolution), show as a band just outside the silhouette; the front faces of the character
// hide the rest. Depth-tested and depth-writing like any opaque surface, so walls and floors in
// front hide it exactly as they hide the body: it never shows a player through geometry. Unshaded:
// one flat colour, readable in shadow and in sunlight alike.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;

uniform vec3 outline_color : source_color = vec3(1.0);
uniform float width_px : hint_range(0.0, 8.0) = 1.4;
uniform float base_height = 648.0;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 view_normal = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
	// The normal's direction on screen, in pixels (so wide screens do not stretch the band).
	vec2 dir = (PROJECTION_MATRIX * vec4(view_normal, 0.0)).xy * VIEWPORT_SIZE;
	float len = length(dir);
	if (len > 0.0001) {
		float pixels = width_px * VIEWPORT_SIZE.y / base_height;
		clip.xy += dir / len * pixels * 2.0 / VIEWPORT_SIZE * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	ALBEDO = outline_color;
}
