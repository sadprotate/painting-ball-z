shader_type spatial;
// PBZ-137 (GAME.md §13.1, GEN-16; presentation.md "Paint trails and splats"): one paint splat on a
// unit quad (facing +Z): an irregular blob with rounded spikes and a few droplets around it, a darker
// rim and a wet highlight, shaded by the scene's light in the toon style. Its shape comes from a seed:
// INSTANCE_CUSTOM.x in the world's MultiMesh pool (PaintMarks), the `seed` instance uniform on a
// character's splat; its colour and fade from COLOR (the pool's instance colour) times `tint`.
// No depth writes: it lies a few millimetres above the surface it marks.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_toon, specular_toon;

instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float seed = -1.0;

varying float v_seed;
varying vec4 v_color;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	v_seed = seed >= 0.0 ? seed : INSTANCE_CUSTOM.x;
	v_color = COLOR * tint;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float s = v_seed * 97.0;
	// The blob: a base radius with three harmonics of seeded phase and strength.
	float edge = 0.56 + 0.1 * sin(a * 5.0 + hash(s) * 6.283) * hash(s + 1.0)
		+ 0.07 * sin(a * 9.0 + hash(s + 2.0) * 6.283)
		+ 0.04 * sin(a * 14.0 + hash(s + 3.0) * 6.283);
	float aa = fwidth(r) * 1.5;
	float body = 1.0 - smoothstep(edge - aa, edge + aa, r);
	// Droplets thrown around it.
	float drops = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float da = hash(s + 10.0 + fi) * 6.283;
		float dd = 0.72 + 0.2 * hash(s + 20.0 + fi);
		float dr = 0.045 + 0.05 * hash(s + 30.0 + fi);
		float d = length(p - vec2(cos(da), sin(da)) * dd);
		drops = max(drops, 1.0 - smoothstep(dr - aa, dr + aa, d));
	}
	float shape = max(body, drops);
	if (shape <= 0.001) {
		discard;
	}
	// Darker rim inside the blob's edge, a light wet highlight off centre.
	float rim = smoothstep(edge - 0.1, edge - 0.03, r) * body;
	float shine = 1.0 - smoothstep(0.0, 0.22, length(p - vec2(-0.18, 0.2)));
	vec3 colour = v_color.rgb * mix(1.0, 0.72, rim);
	colour = mix(colour, vec3(1.0), shine * 0.25 * body);
	ALBEDO = colour;
	ALPHA = shape * v_color.a;
	ROUGHNESS = 0.35;
	SPECULAR = 0.4;
}
