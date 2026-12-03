extends Node
## Autoload "Acoustics": positional sound propagation (docs/features/audio.md "Acoustics").
## evaluate() answers how a sound at a source position reaches the listener: the apparent
## position, a gain factor for obstruction (distance rolloff is applied by the caller), a low-pass
## cutoff for muffling, and the path distance. Batch 03 Task 07 provides the direct-distance
## baseline; obstruction (walls, doors, openings) is added by the acoustics tasks.

const CUTOFF_OPEN := 20500.0


## Result: {position: Vector3, gain: float 0..1, cutoff_hz: float, distance: float}
func evaluate(source: Vector3, listener: Vector3, _hearing_range: float) -> Dictionary:
	return {position = source, gain = 1.0, cutoff_hz = CUTOFF_OPEN, distance = source.distance_to(listener)}
