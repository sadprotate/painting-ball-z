// PBZ-132 (presentation.md "Power auras"): flat aura rings on a horizontal quad: mode 0 a soft
// glow disc at the feet with a brighter rim; mode 1 energy swirls, a few bright arcs sweeping round
// at a radius (Majestic! and above). Additive, unshaded, no depth write, no shadow, no texture.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color_outer : source_color = vec4(0.25, 0.8, 1.0, 1.0);
uniform vec4 color_inner : source_color = vec4(0.9, 0.98, 1.0, 1.0);
uniform float intensity = 1.0;
uniform int mode = 0;
uniform float arcs = 3.0;
uniform float spin = 1.5;  // turns per second (mode 1)
uniform float rainbow = 0.0;

vec3 hue(float h) {
	return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float angle = atan(p.y, p.x) / TAU + 0.5;  // 0..1 around
	vec3 outer = mix(color_outer.rgb, hue(angle + TIME * 0.2), rainbow);
	if (mode == 0) {
		float disc = (1.0 - r) * 0.35;
		float edge = exp(-pow((r - 0.78) / 0.08, 2.0));
		ALBEDO = outer * disc + color_inner.rgb * edge * 0.6;
		ALPHA = clamp(intensity * (disc + edge), 0.0, 1.0);
	} else {
		float band = exp(-pow((r - 0.82) / 0.07, 2.0));
		float sweep = fract(angle * arcs - TIME * spin);
		float arc = smoothstep(0.0, 0.55, sweep) * (1.0 - smoothstep(0.55, 0.62, sweep));
		ALBEDO = mix(outer, color_inner.rgb, arc * arc);
		ALPHA = clamp(intensity * band * arc, 0.0, 1.0);
	}
}
