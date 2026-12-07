shader_type spatial;
// Graybox measuring grid (PBZ-176): world-space lines every metre (minor) and every five metres
// (major), projected on the dominant axis of the surface normal, so distances, heights, gaps and
// slopes read at a glance. Development presentation only; the art tasks replace it (M08).

uniform vec3 base_color : source_color = vec3(0.55);
uniform vec3 line_color : source_color = vec3(0.25);
uniform float minor_spacing = 1.0;
uniform float major_spacing = 5.0;
uniform float line_width = 0.025;
uniform float roughness_value = 0.9;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float grid_lines(vec2 p, float spacing, float width) {
	vec2 distance_to_line = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 aa = fwidth(p) + 1e-4;
	vec2 lines = 1.0 - smoothstep(vec2(width) - aa, vec2(width) + aa, distance_to_line);
	return max(lines.x, lines.y);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 p = n.y >= max(n.x, n.z) ? world_pos.xz : (n.x >= n.z ? world_pos.zy : world_pos.xy);
	float minor = grid_lines(p, minor_spacing, line_width) * 0.45;
	float major = grid_lines(p, major_spacing, line_width * 1.8);
	ALBEDO = mix(base_color, line_color, max(minor, major));
	ROUGHNESS = roughness_value;
}
