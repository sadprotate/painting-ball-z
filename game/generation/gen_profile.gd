class_name GenProfile
extends RefCounted
## PBZ-074 (PROCEDURAL_GENERATION.md §2.1 generation_profile; generation.md "Generation
## descriptor"): the immutable identity of every configuration value that affects what the
## generator builds. A descriptor records the profile's id and digest; a saved seed reproduces
## exactly only while both still match (GAME.md §9.4, GEN-03).
## The values come from the central configuration (BalanceConfig.generation_values(): only the
## generation-affecting values, extended by each generation task that adds one), never from
## graphics quality, the machine or the roster.

const STANDARD := "standard"
const DIGEST_BYTES := 8

var id := STANDARD
var values: Dictionary = {}


## The profile the active configuration defines.
static func current() -> GenProfile:
	var profile := GenProfile.new()
	profile.values = Balance.active().generation_values()
	return profile


## Canonical digest of the id and values (DIGEST_BYTES of SHA-256; CanonicalWriter).
func digest() -> PackedByteArray:
	return CanonicalWriter.signature_of({id = id, values = values}, DIGEST_BYTES)
