// PBZ-180 (ART_DIRECTION.md §6 "launch pads", GEN-06; presentation.md "Environment art"): the landing
// target of a launch pad on a flat quad: a solid outer ring with tick marks turning slowly and pulses
// running inward toward the landing point.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 0.8);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float outer = smoothstep(0.78, 0.82, r) * (1.0 - smoothstep(0.92, 0.96, r));
	float ticks = step(0.5, fract(a * 12.0 / 6.283 + TIME * 0.15)) * smoothstep(0.66, 0.69, r) * (1.0 - smoothstep(0.73, 0.76, r));
	float pulse = fract(TIME * 0.7);
	float wave = 1.0 - smoothstep(0.0, 0.05, abs(r - (0.7 - 0.6 * pulse)));
	float centre = 1.0 - smoothstep(0.1, 0.14, r);
	float shape = max(max(outer, ticks), max(wave * (1.0 - pulse), centre));
	ALBEDO = color.rgb;
	ALPHA = color.a * shape;
}
