shader_type spatial;
// Neutral grayscale beach ball: six alternating gores (object space) so spin and roll are visible.
uniform vec3 light_color : source_color = vec3(0.92);
uniform vec3 dark_color : source_color = vec3(0.42);
uniform float roughness_value = 0.45;

varying vec3 object_pos;

void vertex() {
	object_pos = VERTEX;
}

void fragment() {
	float gore = floor((atan(object_pos.z, object_pos.x) + PI) / (TAU / 6.0));
	bool cap = abs(normalize(object_pos).y) > 0.94;
	ALBEDO = cap ? vec3(0.8) : (mod(gore, 2.0) < 0.5 ? light_color : dark_color);
	ROUGHNESS = roughness_value;
	SPECULAR = 0.4;
}
