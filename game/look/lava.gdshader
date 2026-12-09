// PBZ-180 (ART_DIRECTION.md §6 "lethal voids and hazards", GEN-06; presentation.md "Environment art"): the
// paint-lava of lethal pools. Bright molten bands drift slowly under darker crust plates that break
// apart and close again; the molten parts glow (emission, picked up by bloom) and pulse gently. World
// space, so neighbouring pools flow together; unlit crust keeps it readable in sun and shade.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform vec3 hot_color : source_color = vec3(1.0, 0.86, 0.28);
uniform vec3 warm_color : source_color = vec3(1.0, 0.38, 0.05);
uniform vec3 crust_color : source_color = vec3(0.28, 0.07, 0.05);
uniform float glow = 2.2;

varying vec3 world_position;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz * 0.45;
	vec2 flow = vec2(TIME * 0.05, TIME * 0.032);
	float molten = value_noise(p + flow) * 0.6 + value_noise(p * 2.3 - flow * 1.7) * 0.4;
	float plates = value_noise(p * 1.1 - flow * 0.6 + vec2(value_noise(p * 0.5 + flow) * 0.8));
	float crust = smoothstep(0.52, 0.6, plates);
	float pulse = 0.85 + 0.15 * sin(TIME * 2.0 + molten * 6.283);
	vec3 melt = mix(warm_color, hot_color, molten * molten);
	vec3 colour = mix(melt, crust_color, crust * 0.9);
	ALBEDO = colour * 0.45;
	ROUGHNESS = mix(0.4, 0.95, crust);
	SPECULAR = 0.2;
	EMISSION = melt * (1.0 - crust * 0.85) * glow * pulse;
}
