// PBZ-125 (ART_DIRECTION.md §8 "animated in the menu (ring spin, shine, splashes)"; presentation.md
// "Main-menu scene"): the menu logo's light. A diagonal shine band sweeps across the letters
// (`shine`: the band's position, outside 0..1 none), and a glint runs around the gold ring swoosh
// (`glint_angle` on an ellipse fitted to the ring in the logo's UV), lighting only gold pixels so it
// stays on the ring. Both add light only where the logo is opaque.
shader_type canvas_item;

uniform float shine = -1.0;
uniform float glint_angle = 0.0;
uniform vec2 ring_centre = vec2(0.5, 0.56);
uniform vec2 ring_radii = vec2(0.46, 0.3);
uniform float ring_tilt = -0.14;
uniform float aspect = 1.83;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float band = 1.0 - smoothstep(0.0, 0.07, abs((UV.x * 2.0 + UV.y) / 3.0 - shine));
	vec2 e = vec2(cos(glint_angle) * ring_radii.x, sin(glint_angle) * ring_radii.y);
	float ct = cos(ring_tilt);
	float st = sin(ring_tilt);
	e = vec2(e.x * ct - e.y * st, e.x * st + e.y * ct) + ring_centre;
	float d = length((UV - e) * vec2(aspect, 1.0));
	float glint = 1.0 - smoothstep(0.0, 0.07, d);
	float gold = smoothstep(0.15, 0.45, min(c.r, c.g) - c.b);
	vec3 light = vec3(1.0, 0.96, 0.82) * (band * 0.5 + glint * gold * 0.95);
	COLOR = vec4(c.rgb + light * c.a, c.a);
}
