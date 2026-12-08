// PBZ-083 (ART_DIRECTION.md §3 "outline approach, with a cost per quality level"; presentation.md
// "Rendering foundation"): screen-space outlines drawn by a full-screen quad (OutlinePass) over the
// opaque scene. Depth edges come from the Laplacian of the view depth relative to the depth (scale
// independent, flat slopes give none); the high level adds normal creases from the normal buffer.
// Silhouettes against the sky are drawn on the geometry side; lines fade out with distance.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_texture : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform vec4 outline_color : source_color = vec4(0.1, 0.1, 0.15, 1.0);
// Line offset in pixels at 1080 lines (scaled with the viewport height).
uniform float thickness = 1.0;
uniform float depth_threshold = 0.06;
uniform float normal_threshold = 0.4;
uniform bool use_normals = true;
uniform float fade_start = 150.0;
uniform float fade_end = 320.0;

const float SKY_DEPTH = 1000000.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_projection) {
	float raw = texture(depth_texture, uv).r;
	if (raw <= 0.0000001) {
		return SKY_DEPTH;
	}
	vec4 view = inv_projection * vec4(uv * 2.0 - 1.0, raw, 1.0);
	return -view.z / view.w;
}

vec3 view_normal(vec2 uv) {
	return normalize(texture(normal_texture, uv).xyz * 2.0 - 1.0);
}

void fragment() {
	vec2 step_uv = thickness * max(VIEWPORT_SIZE.y / 1080.0, 1.0) / VIEWPORT_SIZE;
	float centre = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float edge = 0.0;
	if (centre < SKY_DEPTH * 0.5) {
		float left = view_depth(SCREEN_UV - vec2(step_uv.x, 0.0), INV_PROJECTION_MATRIX);
		float right = view_depth(SCREEN_UV + vec2(step_uv.x, 0.0), INV_PROJECTION_MATRIX);
		float up = view_depth(SCREEN_UV - vec2(0.0, step_uv.y), INV_PROJECTION_MATRIX);
		float down = view_depth(SCREEN_UV + vec2(0.0, step_uv.y), INV_PROJECTION_MATRIX);
		float laplacian = abs(min(left, centre * 4.0) + min(right, centre * 4.0) + min(up, centre * 4.0) + min(down, centre * 4.0) - 4.0 * centre) / centre;
		edge = smoothstep(depth_threshold, depth_threshold * 1.6, laplacian);
		if (use_normals) {
			vec3 n = view_normal(SCREEN_UV);
			float crease = max(max(1.0 - dot(n, view_normal(SCREEN_UV - vec2(step_uv.x, 0.0))), 1.0 - dot(n, view_normal(SCREEN_UV + vec2(step_uv.x, 0.0)))),
					max(1.0 - dot(n, view_normal(SCREEN_UV - vec2(0.0, step_uv.y))), 1.0 - dot(n, view_normal(SCREEN_UV + vec2(0.0, step_uv.y)))));
			edge = max(edge, smoothstep(normal_threshold, normal_threshold * 1.4, crease));
		}
		edge *= 1.0 - smoothstep(fade_start, fade_end, centre);
	}
	ALBEDO = outline_color.rgb;
	ALPHA = edge * outline_color.a;
}
