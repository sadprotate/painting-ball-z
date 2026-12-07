## Loads every project script and scene (autoloads present) and reports any that fail.
## Run: godot --headless --path . res://tests/probes/compile_probe.tscn   (exit 0 = all loaded)
extends Node

## res://world holds Painting Ball Z arenas (PBZ-176 onward); res://tests/fixtures the demonstration
## map and other test fixtures (PBZ-010). Missing roots are skipped.
const ROOTS: PackedStringArray = ["res://core", "res://net", "res://audio", "res://ui", "res://game", "res://world", "res://tests/fixtures"]


func _ready() -> void:
	var failures := PackedStringArray()
	var count := 0
	for root in ROOTS:
		if not DirAccess.dir_exists_absolute(root):
			continue
		for path in _files(root):
			count += 1
			var res := load(path)
			# load() still returns a GDScript that failed to parse; can_instantiate() exposes it.
			if res == null or (res is GDScript and not (res as GDScript).can_instantiate()):
				failures.append(path)
	print("COMPILE checked %d files, %d failed %s" % [count, failures.size(), str(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)


func _files(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(dir_path):
		if file.ends_with(".gd") or file.ends_with(".tscn") or file.ends_with(".tres"):
			out.append(dir_path.path_join(file))
	for sub in DirAccess.get_directories_at(dir_path):
		out.append_array(_files(dir_path.path_join(sub)))
	return out
