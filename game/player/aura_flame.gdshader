// PBZ-132 (GAME.md §5, ART_DIRECTION.md §10; presentation.md "Power auras"): the anime flame aura
// around another player's character. A quad that turns about its vertical axis to face the camera,
// through the character's centre: the character's visible surface is always nearer than the quad,
// so the flames burn around and behind the silhouette and never over it (team colours stay
// readable). Flame tongues rise from the feet, tallest in the middle, flicker and sway; their
// edges are bright, their insides translucent, streaks run upward. Additive, unshaded, no depth
// write, no shadow. Everything is drawn here: no texture.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color_outer : source_color = vec4(0.25, 0.8, 1.0, 1.0);
uniform vec4 color_inner : source_color = vec4(0.9, 0.98, 1.0, 1.0);
uniform float intensity = 1.0;
uniform float speed = 1.0;
uniform float tongues = 9.0;
uniform float pulse = 0.0;    // 0..1: depth of the intensity pulse
uniform float rainbow = 0.0;  // 0..1: hue cycling (Super God Man!)
instance uniform float seed = 0.0;  // per character, so auras of one tier never flicker in step
instance uniform float burst = 0.0;  // 0..1: the power-up flare of a tier increase, fading

float hash(float n) {
	return fract(sin(n * 12.9898 + 4.1414) * 43758.5453);
}

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

vec3 hue(float h) {
	return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

void vertex() {
	// Face the camera about the local vertical axis (cylindrical billboard), keeping the scale.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
		vec4(0.0, 1.0, 0.0, 0.0),
		vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);  // x -1..1 across, y 0 at the feet .. 1 at the top
	float t = TIME * speed + seed * 17.0;
	float sway = (noise1(p.y * 3.0 - t * 2.2) - 0.5) * 0.22 * p.y;
	float x = p.x + sway;
	float cover = 0.0;
	float rim = 0.0;
	for (int k = 0; k < 14; k++) {
		float fk = float(k);
		if (fk >= tongues) {
			break;
		}
		float cx = mix(-0.78, 0.78, (fk + 0.5) / tongues) + (hash(fk + seed) - 0.5) * 0.1;
		float h = (0.62 + 0.36 * hash(fk * 7.3 + seed)) * (1.0 - 0.5 * cx * cx);
		h *= 0.84 + 0.16 * sin(t * 5.0 + fk * 2.1);
		float w = 0.15 + 0.06 * hash(fk * 3.1 + seed);
		float yy = p.y / h;
		if (yy < 1.0) {
			float half_width = w * pow(1.0 - yy, 0.6) * (0.55 + 0.45 * smoothstep(0.0, 0.3, yy));
			float d = abs(x - cx) / max(half_width, 0.001);
			float inside = 1.0 - smoothstep(0.8, 1.0, d);
			cover = max(cover, inside);
			rim = max(rim, inside * smoothstep(0.35, 0.95, max(d, yy * yy)));
		}
	}
	float streaks = smoothstep(0.55, 1.0, noise1(x * 11.0 + seed * 5.0) * noise1(p.y * 5.0 - t * 4.0) * 1.8);
	float base = smoothstep(0.0, 0.06, p.y);
	float beat = 1.0 - pulse * 0.4 * (0.5 + 0.5 * sin(TIME * 8.0));
	vec3 outer = mix(color_outer.rgb, hue(p.y * 0.6 + x * 0.15 - TIME * 0.25), rainbow);
	vec3 col = outer * (0.28 * cover + 0.35 * streaks * cover) + color_inner.rgb * rim * 0.85;
	ALBEDO = col;
	ALPHA = clamp(intensity * (beat + burst) * base * max(cover * 0.45, rim), 0.0, 1.0);
}
