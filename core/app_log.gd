class_name AppLog
extends RefCounted
## Concise categorized logging to stdout/stderr (and Godot's log file) plus a short in-memory
## history for diagnostics. Never pass credentials, tokens or voice data to these functions.

const MAX_HISTORY := 100

static var _history: PackedStringArray = []


static func info(category: String, message: String) -> void:
	_write("INFO", category, message)


static func warn(category: String, message: String) -> void:
	_write("WARN", category, message)


static func error(category: String, message: String) -> void:
	_write("ERROR", category, message)


static func history(count: int = 10) -> PackedStringArray:
	return _history.slice(maxi(0, _history.size() - count))


static func _write(level: String, category: String, message: String) -> void:
	var line := "[%s] %s [%s] %s" % [Time.get_time_string_from_system(), level, category, message]
	if level == "ERROR":
		printerr(line)
	else:
		print(line)
	_history.append(line)
	if _history.size() > MAX_HISTORY:
		_history.remove_at(0)
