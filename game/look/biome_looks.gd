class_name BiomeLooks
extends RefCounted
## PBZ-083 (ART_DIRECTION.md §3 and §6, GAME.md §9, PROCEDURAL_GENERATION.md §5, GEN-06;
## presentation.md "Rendering foundation"): the visual profile of every biome of the selection
## stage (GenSelectionStage.BIOME_IDS): sky, sun, ambient (shadow tint), aerial fog, colour grading,
## outline colour and the toon parameters of every terrain material key. Sunny everywhere; colours
## are original, saturated and bright, kept a step below the team colours and paint so players,
## paintballs, objectives and loot stand out. These are art values (presentation only, identical on
## every peer, never part of the arena signature).

## Material keys the generators use (TerrainKit pieces' `material`): every profile styles each one.
const MATERIAL_KEYS: Array[String] = ["ground", "rock", "path", "structure", "accent", "ice", "snow", "sand"]

## Toon parameters per material key before the biome's own values (toon.gdshader uniforms).
const MATERIAL_DEFAULTS := {
	"ground": {"top_threshold": 0.6, "patch_strength": 0.12, "speckle_strength": 0.06, "strata_strength": 0.22, "strata_spacing": 0.8},
	"rock": {"top_threshold": 0.72, "patch_strength": 0.08, "speckle_strength": 0.08, "strata_strength": 0.3, "strata_spacing": 0.6},
	"path": {"top_threshold": 0.5, "patch_strength": 0.05, "speckle_strength": 0.07, "tile_size": 1.6, "tile_line": 0.05, "tile_strength": 0.18},
	"structure": {"top_threshold": 0.7, "patch_strength": 0.05, "speckle_strength": 0.04, "tile_size": 1.2, "tile_line": 0.06, "tile_strength": 0.3, "rim_strength": 0.2},
	"accent": {"top_threshold": 0.7, "patch_strength": 0.03, "speckle_strength": 0.03, "rim_strength": 0.3},
	"ice": {"top_threshold": 0.5, "patch_strength": 0.06, "speckle_strength": 0.03, "rim_strength": 0.6, "rim_power": 2.0, "sparkle": 0.6},
	"snow": {"top_threshold": 0.55, "patch_strength": 0.05, "speckle_strength": 0.03, "sparkle": 0.5, "rim_strength": 0.25},
	"sand": {"top_threshold": 0.55, "patch_strength": 0.1, "speckle_strength": 0.08},
}

## Biome profiles. Sky: zenith, horizon, abyss (below the horizon), cloud colours and coverage,
## cloud_sea (0–1), optional planet. Sun: colour, energy, elevation and azimuth (degrees).
## Ambient: colour and energy (the shadow tint of the toon bands). Grade: saturation, contrast.
## Materials: top and side colours per key (side defaults to the top) plus toon overrides.
const PROFILES := {
	"grassland": {
		"sky": {"zenith": Color(0.22, 0.52, 0.9), "horizon": Color(0.78, 0.91, 1.0), "abyss": Color(0.34, 0.56, 0.86),
			"cloud_light": Color(1.0, 1.0, 1.0), "cloud_shade": Color(0.76, 0.84, 0.96), "coverage": 0.56, "cloud_sea": 0.0},
		"sun": {"color": Color(1.0, 0.96, 0.86), "energy": 0.8, "elevation": 52.0, "azimuth": 35.0},
		"ambient": {"color": Color(0.62, 0.72, 0.92), "energy": 0.9},
		"grade": {"saturation": 1.15, "contrast": 1.05},
		"outline": Color(0.1, 0.16, 0.12),
		"materials": {
			"ground": {"top": Color(0.42, 0.74, 0.3), "side": Color(0.64, 0.47, 0.3)},
			"rock": {"top": Color(0.52, 0.72, 0.34), "side": Color(0.6, 0.58, 0.54)},
			"path": {"top": Color(0.88, 0.78, 0.56), "side": Color(0.72, 0.6, 0.42)},
			"structure": {"top": Color(0.93, 0.88, 0.78), "side": Color(0.86, 0.8, 0.7)},
			"accent": {"top": Color(0.88, 0.45, 0.26)},
			"ice": {"top": Color(0.72, 0.9, 1.0), "side": Color(0.58, 0.8, 0.95)},
			"snow": {"top": Color(0.96, 0.97, 1.0), "side": Color(0.82, 0.87, 0.95)},
			"sand": {"top": Color(0.94, 0.86, 0.6), "side": Color(0.84, 0.72, 0.5)},
		},
	},
	"snow": {
		"sky": {"zenith": Color(0.16, 0.45, 0.9), "horizon": Color(0.84, 0.93, 1.0), "abyss": Color(0.5, 0.66, 0.9),
			"cloud_light": Color(1.0, 1.0, 1.0), "cloud_shade": Color(0.8, 0.86, 0.98), "coverage": 0.6, "cloud_sea": 0.0},
		"sun": {"color": Color(1.0, 0.97, 0.92), "energy": 0.55, "elevation": 40.0, "azimuth": 120.0},
		"ambient": {"color": Color(0.66, 0.76, 0.98), "energy": 0.78},
		"grade": {"saturation": 1.1, "contrast": 1.06},
		"outline": Color(0.13, 0.18, 0.34),
		"materials": {
			"ground": {"top": Color(0.94, 0.96, 1.0), "side": Color(0.6, 0.7, 0.86), "strata_strength": 0.15},
			"rock": {"top": Color(0.9, 0.93, 1.0), "side": Color(0.52, 0.56, 0.68)},
			"path": {"top": Color(0.78, 0.84, 0.95), "side": Color(0.64, 0.7, 0.86)},
			"structure": {"top": Color(0.7, 0.74, 0.88), "side": Color(0.58, 0.58, 0.72)},
			"accent": {"top": Color(0.8, 0.3, 0.27)},
			"ice": {"top": Color(0.66, 0.89, 1.0), "side": Color(0.5, 0.78, 0.96)},
			"snow": {"top": Color(0.97, 0.98, 1.0), "side": Color(0.8, 0.86, 0.96)},
			"sand": {"top": Color(0.88, 0.84, 0.76), "side": Color(0.72, 0.68, 0.64)},
		},
	},
	"rocky": {
		"sky": {"zenith": Color(0.26, 0.52, 0.86), "horizon": Color(0.98, 0.87, 0.72), "abyss": Color(0.78, 0.6, 0.5),
			"cloud_light": Color(1.0, 0.97, 0.92), "cloud_shade": Color(0.9, 0.78, 0.72), "coverage": 0.64, "cloud_sea": 0.0},
		"sun": {"color": Color(1.0, 0.92, 0.78), "energy": 0.85, "elevation": 58.0, "azimuth": 250.0},
		"ambient": {"color": Color(0.7, 0.64, 0.74), "energy": 0.85},
		"grade": {"saturation": 1.12, "contrast": 1.08},
		"outline": Color(0.2, 0.1, 0.07),
		"materials": {
			"ground": {"top": Color(0.82, 0.58, 0.36), "side": Color(0.64, 0.38, 0.24), "strata_strength": 0.32},
			"rock": {"top": Color(0.76, 0.5, 0.32), "side": Color(0.56, 0.33, 0.22), "strata_strength": 0.4},
			"path": {"top": Color(0.93, 0.78, 0.52), "side": Color(0.78, 0.6, 0.4)},
			"structure": {"top": Color(0.9, 0.76, 0.56), "side": Color(0.82, 0.66, 0.48)},
			"accent": {"top": Color(0.2, 0.62, 0.62)},
			"ice": {"top": Color(0.7, 0.9, 0.98), "side": Color(0.56, 0.8, 0.92)},
			"snow": {"top": Color(0.97, 0.95, 0.93), "side": Color(0.86, 0.82, 0.8)},
			"sand": {"top": Color(0.96, 0.82, 0.56), "side": Color(0.84, 0.66, 0.44)},
		},
	},
	"alien": {
		"sky": {"zenith": Color(0.32, 0.2, 0.62), "horizon": Color(0.98, 0.62, 0.78), "abyss": Color(0.42, 0.26, 0.6),
			"cloud_light": Color(1.0, 0.88, 0.96), "cloud_shade": Color(0.78, 0.6, 0.86), "coverage": 0.62, "cloud_sea": 0.0,
			"planet_size": 0.16, "planet_direction": Vector3(-0.55, 0.42, -0.72), "planet_color": Color(0.36, 0.86, 0.8),
			"ring_color": Color(1.0, 0.84, 0.56), "ring_strength": 0.85},
		"sun": {"color": Color(1.0, 0.9, 0.96), "energy": 0.8, "elevation": 48.0, "azimuth": 70.0},
		"ambient": {"color": Color(0.68, 0.58, 0.9), "energy": 0.9},
		"grade": {"saturation": 1.18, "contrast": 1.06},
		"outline": Color(0.12, 0.05, 0.2),
		"materials": {
			"ground": {"top": Color(0.34, 0.84, 0.74), "side": Color(0.46, 0.3, 0.62)},
			"rock": {"top": Color(0.56, 0.4, 0.76), "side": Color(0.38, 0.26, 0.56)},
			"path": {"top": Color(0.96, 0.8, 0.5), "side": Color(0.8, 0.62, 0.42)},
			"structure": {"top": Color(0.88, 0.88, 0.98), "side": Color(0.76, 0.74, 0.9)},
			"accent": {"top": Color(1.0, 0.56, 0.2), "emission_color": Color(1.0, 0.5, 0.2), "emission_strength": 0.25},
			"ice": {"top": Color(0.62, 0.96, 0.92), "side": Color(0.46, 0.82, 0.86)},
			"snow": {"top": Color(0.94, 0.9, 1.0), "side": Color(0.8, 0.74, 0.94)},
			"sand": {"top": Color(0.98, 0.76, 0.6), "side": Color(0.84, 0.6, 0.52)},
		},
	},
	"cloud": {
		"sky": {"zenith": Color(0.3, 0.62, 1.0), "horizon": Color(1.0, 0.95, 0.9), "abyss": Color(0.88, 0.86, 0.96),
			"cloud_light": Color(1.0, 1.0, 1.0), "cloud_shade": Color(0.84, 0.84, 0.97), "coverage": 0.6, "cloud_sea": 1.0},
		"sun": {"color": Color(1.0, 0.98, 0.93), "energy": 0.55, "elevation": 62.0, "azimuth": 160.0},
		"ambient": {"color": Color(0.78, 0.82, 0.98), "energy": 0.78},
		"grade": {"saturation": 1.08, "contrast": 1.04},
		"outline": Color(0.19, 0.21, 0.44),
		"materials": {
			"ground": {"top": Color(0.98, 0.97, 1.0), "side": Color(0.8, 0.82, 0.96), "strata_strength": 0.12, "patch_strength": 0.06},
			"rock": {"top": Color(0.92, 0.88, 0.98), "side": Color(0.76, 0.74, 0.9)},
			"path": {"top": Color(1.0, 0.88, 0.6), "side": Color(0.92, 0.76, 0.5)},
			"structure": {"top": Color(0.99, 0.94, 0.8), "side": Color(0.95, 0.86, 0.66)},
			"accent": {"top": Color(0.96, 0.52, 0.62)},
			"ice": {"top": Color(0.74, 0.92, 1.0), "side": Color(0.6, 0.82, 0.98)},
			"snow": {"top": Color(1.0, 1.0, 1.0), "side": Color(0.86, 0.88, 0.98)},
			"sand": {"top": Color(1.0, 0.9, 0.7), "side": Color(0.92, 0.8, 0.62)},
		},
	},
}


## The profile of `biome` (the grassland profile for an unknown id).
static func profile(biome: String) -> Dictionary:
	return PROFILES.get(biome, PROFILES["grassland"])


## Toon shader parameters of material `key` in `biome`: defaults, then the biome's values, with
## the colours under their uniform names.
static func material_parameters(biome: String, key: String) -> Dictionary:
	var parameters: Dictionary = (MATERIAL_DEFAULTS.get(key, {}) as Dictionary).duplicate()
	var own: Dictionary = (profile(biome)["materials"] as Dictionary).get(key, {})
	for name: String in own:
		if name == "top":
			parameters["top_color"] = own[name]
		elif name == "side":
			parameters["side_color"] = own[name]
		else:
			parameters[name] = own[name]
	if not parameters.has("side_color"):
		parameters["side_color"] = parameters.get("top_color", Color(0.6, 0.6, 0.6))
	return parameters
