// PBZ-139 (GAME.md §11 "clearly show protection status"): the spawn protection shield other
// players see around a protected character. An additive bubble: a bright rim facing away from the
// viewer (fresnel), faint bands of light rising through it, a slow pulse, and a fast flicker in the
// last second before it expires. `left` (seconds of protection left) is set per character.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.45, 0.85, 1.0);
uniform float strength = 0.9;
instance uniform float left = 3.0;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, 2.2);
	// Bands rising through the bubble (by height on the mesh: UV.y runs top to bottom).
	float bands = smoothstep(0.75, 1.0, sin((1.0 - UV.y) * 26.0 - TIME * 5.0) * 0.5 + 0.5);
	float pulse = 0.85 + 0.15 * sin(TIME * 6.2831 * 1.4);
	// Flickers in the last second: half its strength every other 1/12 s.
	float flicker = left < 1.0 ? mix(0.35, 1.0, step(0.5, fract(TIME * 6.0))) : 1.0;
	float glow = (rim * 0.85 + 0.06 + bands * 0.12 * (0.4 + rim)) * pulse * flicker * strength;
	ALBEDO = tint * glow;
}
