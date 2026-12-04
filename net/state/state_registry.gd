class_name StateRegistry
extends RefCounted
## Registry of synchronized and recoverable state sections (docs/features/recovery.md "State
## registry"). Each networked system registers the state it owns; snapshots are built from and
## restored into these sections, so no single script hard-codes the whole world.
##
## A section is plain data (no objects; it must survive var_to_bytes/bytes_to_var):
##   register("objectives", 1, capture, restore, {depends_on = ["players"], scope = Scope.WORLD,
##       validate = func(data) -> String, on_authority = func(as_host: bool) -> void})
##   capture(context: Dictionary) -> Variant   null = nothing to save right now (section omitted)
##   restore(data: Variant, context: Dictionary) -> void
##   validate(data: Variant) -> String          "" = acceptable (optional)
##   on_authority(as_host: bool)                optional: this peer became / stopped being host
## Context keys: reason ("late_join", "reconnect", "migration", "restore", "session"), as_host
## (restoring as the authority), local_user_id, epoch.
## Sections restore in dependency order; a section whose dependency is part of the same restore
## pass but failed or was skipped is skipped too (a dependency absent from the snapshot, or outside
## the pass's scopes, does not block it; B06 O-11). Versions are per section: a snapshot section with another version is rejected.

enum Scope { SESSION, WORLD }

var _sections: Dictionary = {}  # key -> descriptor
var _order: Array[String] = []
var _order_dirty := true


## Registers (or replaces) a section. Returns false when the arguments are invalid.
func register(key: String, version: int, capture: Callable, restore: Callable, options: Dictionary = {}) -> bool:
	if key == "" or version < 1 or not capture.is_valid() or not restore.is_valid():
		AppLog.error("state", "Invalid state section registration '%s'." % key)
		return false
	var depends: PackedStringArray = []
	for dep: Variant in options.get("depends_on", []):
		depends.append(str(dep))
	_sections[key] = {
		key = key, version = version, capture = capture, restore = restore,
		validate = options.get("validate", Callable()), on_authority = options.get("on_authority", Callable()),
		depends_on = depends, scope = int(options.get("scope", Scope.WORLD)),
	}
	_order_dirty = true
	return true


func unregister(key: String) -> void:
	if _sections.erase(key):
		_order_dirty = true


func has(key: String) -> bool:
	return _sections.has(key)


func keys() -> PackedStringArray:
	return PackedStringArray(order())


func version_of(key: String) -> int:
	return int(_sections.get(key, {}).get("version", 0))


## Section keys in dependency order (dependencies first; ties alphabetical, so every peer agrees).
## Cycles and unknown dependencies are logged; affected sections go last.
func order() -> Array[String]:
	if not _order_dirty:
		return _order
	var result: Array[String] = []
	var placed := {}
	var keys_sorted: Array = _sections.keys()
	keys_sorted.sort()
	var progress := true
	while progress and placed.size() < keys_sorted.size():
		progress = false
		for key: String in keys_sorted:
			if placed.has(key):
				continue
			var ready := true
			for dep: String in _sections[key].depends_on:
				if _sections.has(dep) and not placed.has(dep):
					ready = false
			if ready:
				placed[key] = true
				result.append(key)
				progress = true
	for key: String in keys_sorted:
		if not placed.has(key):
			AppLog.error("state", "State section '%s' has a dependency cycle." % key)
			result.append(key)
	_order = result
	_order_dirty = false
	return _order


## Captures the sections of the given scopes: {key: {v: version, d: data}}.
func capture(context: Dictionary, scopes: Array = [Scope.SESSION, Scope.WORLD]) -> Dictionary:
	var out := {}
	for key in order():
		var section: Dictionary = _sections[key]
		if not (int(section.scope) in scopes):
			continue
		var data: Variant = section.capture.call(context)
		if data != null:
			out[key] = {v = int(section.version), d = data}
	return out


## "" when every section present is known, has the expected version and passes its validator.
## Unknown sections are allowed (a newer peer may know more) and ignored on restore.
func problem(sections: Variant) -> String:
	if not sections is Dictionary:
		return "sections missing"
	for key: Variant in sections:
		var entry: Variant = sections[key]
		if not entry is Dictionary or not (entry as Dictionary).has("d"):
			return "section '%s' malformed" % key
		if not _sections.has(str(key)):
			continue
		var section: Dictionary = _sections[str(key)]
		if int((entry as Dictionary).get("v", 0)) != int(section.version):
			return "section '%s' version %s, expected %d" % [key, (entry as Dictionary).get("v"), section.version]
		var validate: Callable = section.validate
		if validate.is_valid():
			var issue := str(validate.call(entry.d))
			if issue != "":
				return "section '%s': %s" % [key, issue]
	return ""


## Restores sections in dependency order. Returns {ok, restored: Array, skipped: Array, error}.
## Call problem() first; restore() re-checks each section and skips what does not pass.
func restore(sections: Dictionary, context: Dictionary, scopes: Array = [Scope.SESSION, Scope.WORLD]) -> Dictionary:
	var restored: Array[String] = []
	var skipped: Array[String] = []
	var done := {}
	for key in order():
		var section: Dictionary = _sections[key]
		if not (int(section.scope) in scopes) or not sections.has(key):
			continue
		var blocked := false
		for dep: String in section.depends_on:
			# A dependency outside this pass's scopes was restored separately (or is not part of it).
			if _sections.has(dep) and sections.has(dep) and int(_sections[dep].scope) in scopes and not done.has(dep):
				blocked = true
		var entry: Variant = sections[key]
		if blocked or problem({key: entry}) != "":
			skipped.append(key)
			continue
		section.restore.call((entry as Dictionary).d, context)
		done[key] = true
		restored.append(key)
	if not skipped.is_empty():
		AppLog.warn("state", "Skipped state sections: %s." % ", ".join(skipped))
	return {ok = skipped.is_empty(), restored = restored, skipped = skipped, error = "" if skipped.is_empty() else "skipped " + ", ".join(skipped)}


## Tells every section that this peer became (true) or stopped being (false) the authority.
func authority_changed(as_host: bool) -> void:
	for key in order():
		var hook: Callable = _sections[key].on_authority
		if hook.is_valid():
			hook.call(as_host)
