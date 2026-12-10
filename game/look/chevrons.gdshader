// PBZ-180 (ART_DIRECTION.md §6 "wind/fan volumes, launch pads", GEN-06; presentation.md "Environment art"):
// glowing chevrons running along a flat quad (launch pad arrows, wind lanes on the ground). The quad's
// UV.y runs from its leading edge (0) to its trailing edge (1); chevrons scroll toward the leading
// edge at `speed` per second, `count` along its length, fading at both ends.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 0.8);
uniform float count = 3.0;
uniform float speed = 0.8;
uniform float thickness = 0.28;

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float v = fract(UV.y * count - x * 0.45 + TIME * speed);
	float band = smoothstep(0.0, 0.06, v) * (1.0 - smoothstep(thickness, thickness + 0.06, v));
	float ends = smoothstep(0.0, 0.12, UV.y) * smoothstep(0.0, 0.12, 1.0 - UV.y);
	float sides = 1.0 - smoothstep(0.85, 1.0, x);
	ALBEDO = mix(color.rgb, vec3(1.0), band * 0.35);
	ALPHA = color.a * band * ends * sides;
}
