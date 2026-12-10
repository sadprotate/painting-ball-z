// PBZ-083 (ART_DIRECTION.md §3 "sky and sun lighting", PROCEDURAL_GENERATION.md §5: sunny only,
// background clouds and planets as noninteractive scenery; presentation.md "Rendering foundation"):
// the stylized sky of every biome. A sharp horizon gradient over an abyss colour below (arenas float
// over the void), the sun disc and halo from the first directional light, an optional planet with a
// ring, cel-shaded puffy clouds above the horizon and an optional cloud sea below it. Static: no
// time-based motion, so it costs no radiance updates.
shader_type sky;

group_uniforms sky_colours;
uniform vec3 zenith_color : source_color = vec3(0.25, 0.55, 0.9);
uniform vec3 horizon_color : source_color = vec3(0.8, 0.92, 1.0);
uniform vec3 abyss_color : source_color = vec3(0.35, 0.55, 0.85);
uniform float horizon_sharpness : hint_range(0.5, 6.0) = 2.5;

group_uniforms sun;
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.86);
uniform float sun_size : hint_range(0.005, 0.2) = 0.04;
uniform float sun_halo : hint_range(0.0, 2.0) = 0.35;

group_uniforms clouds;
uniform vec3 cloud_light : source_color = vec3(1.0);
uniform vec3 cloud_shade : source_color = vec3(0.78, 0.84, 0.95);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.55;
uniform float cloud_scale = 1.4;
uniform float cloud_sea : hint_range(0.0, 1.0) = 0.0;

group_uniforms planet;
uniform float planet_size : hint_range(0.0, 0.5) = 0.0;
uniform vec3 planet_direction = vec3(-0.5, 0.35, -0.8);
uniform vec3 planet_color : source_color = vec3(0.4, 0.85, 0.8);
uniform vec3 ring_color : source_color = vec3(1.0, 0.85, 0.6);
uniform float ring_strength : hint_range(0.0, 1.0) = 0.0;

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

float fbm(vec2 p) {
	float sum = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += value_noise(p) * amplitude;
		p = p * 2.03 + vec2(13.1, 7.7);
		amplitude *= 0.5;
	}
	return sum;
}

// Cel-shaded cloud colour and cover at plane coordinates `uv`; `toward_sun` shifts the light sample.
vec4 clouds(vec2 uv, vec2 toward_sun, float coverage) {
	float density = fbm(uv);
	float cover = smoothstep(coverage, coverage + 0.035, density);
	float lit = step(fbm(uv + toward_sun * 0.12), density + 0.015);
	return vec4(mix(cloud_shade, cloud_light, lit), cover);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;
	vec3 colour;
	if (up >= 0.0) {
		colour = mix(horizon_color, zenith_color, pow(up, 1.0 / horizon_sharpness));
	} else {
		colour = mix(horizon_color, abyss_color, pow(-up, 0.6));
	}
	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	if (LIGHT0_ENABLED) {
		float facing = dot(dir, sun_dir);
		colour += sun_color * pow(max(facing, 0.0), 48.0) * sun_halo;
		float angle = acos(clamp(facing, -1.0, 1.0));
		colour = mix(colour, sun_color * 2.2, 1.0 - smoothstep(sun_size, sun_size * 1.12, angle));
	}
	if (planet_size > 0.0) {
		vec3 axis = normalize(planet_direction);
		vec3 side = normalize(cross(axis, vec3(0.0, 1.0, 0.0)));
		vec3 rise = cross(side, axis);
		vec2 local = vec2(dot(dir, side), dot(dir, rise)) / planet_size;
		float facing = dot(dir, axis);
		if (facing > 0.0) {
			float radius = length(local);
			float disc = 1.0 - smoothstep(0.97, 1.0, radius);
			vec3 sphere = vec3(local, sqrt(max(1.0 - radius * radius, 0.0)));
			vec3 light_local = normalize(vec3(dot(sun_dir, side), dot(sun_dir, rise), dot(sun_dir, axis)));
			float day = step(0.0, dot(sphere, light_local) + 0.25);
			vec3 surface = planet_color * mix(0.55, 1.0, day) * (0.92 + 0.08 * value_noise(local * 5.0));
			// A tilted ring: an ellipse band, hidden behind the disc on its far half.
			vec2 tilted = vec2(local.x * 0.94 + local.y * 0.34, (local.y * 0.94 - local.x * 0.34) * 3.6);
			float ring_radius = length(tilted);
			float ring = ring_strength * smoothstep(1.35, 1.42, ring_radius) * (1.0 - smoothstep(1.95, 2.05, ring_radius));
			ring *= (disc > 0.5 && tilted.y > 0.0) ? 0.0 : 1.0;
			colour = mix(colour, surface, disc);
			colour = mix(colour, ring_color, ring);
		}
	}
	if (up > 0.015) {
		vec4 c = clouds(dir.xz / (up + 0.12) * cloud_scale, sun_dir.xz, cloud_coverage);
		colour = mix(colour, c.rgb, c.a * smoothstep(0.015, 0.12, up));
	}
	if (cloud_sea > 0.0 && up < -0.01) {
		vec4 c = clouds(dir.xz / (-up + 0.06) * cloud_scale * 0.6 + 31.0, sun_dir.xz, 0.42);
		colour = mix(colour, c.rgb, c.a * cloud_sea * smoothstep(0.01, 0.08, -up));
	}
	COLOR = colour;
}
