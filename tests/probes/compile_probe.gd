## Loads every project script and scene (autoloads present) and reports any that fail.
## Run: godot --headless --path . res://tests/probes/compile_probe.tscn   (exit 0 = all loaded)
extends Node

const ROOTS: PackedStringArray = ["res://core", "res://net", "res://audio", "res://ui", "res://world", "res://addons/mft_export"]


func _ready() -> void:
	var failures := PackedStringArray()
	var count := 0
	for root in ROOTS:
		for path in _files(root):
			count += 1
			if load(path) == null:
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
