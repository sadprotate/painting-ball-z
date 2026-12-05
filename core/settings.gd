extends Node
## Autoload "Settings": local player preferences, persisted per profile (Profile.settings_path()).
## docs/features/settings_ui.md "Settings architecture".
##
## Registered settings (SettingsSchema registers every MFT setting; games add theirs with define())
## have a stable id "<section>/<key>", a category, a label, a default, a type with range/options,
## validation, an optional apply callback (runtime effect of a change) and a visibility rule. The id
## is also the storage location ([section] key in the ConfigFile): one setting, one location, one
## source of truth. Missing values fall back to the default; invalid stored values are replaced by
## the default (logged); keys of registered sections that are no longer registered are obsolete and
## removed when the file is loaded. Unregistered sections ([player], [voice_players], [keybinds],
## [controller_binds], [meta]) are read and written with get_value()/set_value().
##
## Saving: every change is kept in memory at once and written after SAVE_DELAY_SEC without further
## changes (debounced auto-save, so dragging a slider does not write every frame); save_now() is the
## explicit Save Settings button and flush() runs on exit. saved(ok, explicit) reports each write.
## Pending values (set_pending) are display changes waiting for confirmation: they are applied and
## returned by get_setting() but never written until commit_pending().

signal player_name_changed(new_name: String)
## After every write attempt; explicit = the Save Settings button (save_now()).
signal saved(ok: bool, explicit: bool)
## A registered setting changed (also on reset, pending and commit).
signal setting_changed(id: String, value: Variant)
## Visibility rules changed (set_hidden); the settings window rebuilds its rows.
signal visibility_changed

## Bump when stored keys or value meanings change; _migrate() converts older files.
const CONFIG_VERSION := 2
const SAVE_DELAY_SEC := 0.5

## The MFT categories, in menu order: id -> label. Games may add categories (add_category()).
var categories: Array[Dictionary] = [
	{id = "gameplay", label = "Gameplay"}, {id = "camera", label = "Camera"}, {id = "video", label = "Video"},
	{id = "graphics", label = "Graphics"}, {id = "audio", label = "Audio"}, {id = "voice", label = "Voice"},
	{id = "controls", label = "Controls"}, {id = "keybinds", label = "Keybinds"}, {id = "controller", label = "Controller"},
]

var path := ""
var last_save_ok := true
var _config := ConfigFile.new()
var _defs: Dictionary = {}  # id -> definition
var _order: Array[String] = []  # registration order (menu order inside a category)
var _cache: Dictionary = {}  # id -> validated value
var _pending: Dictionary = {}  # id -> unconfirmed value (display changes)
var _hidden: Dictionary = {}  # setting id or category id -> true
var _reset_hooks: Dictionary = {}  # category -> Array[Callable] (keybinds, controller bindings)
var _dirty := false
var _save_timer: Timer
var _applying_reset := false


func _ready() -> void:
	path = Profile.settings_path()
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY_SEC
	_save_timer.timeout.connect(_write.bind(false))
	add_child(_save_timer)
	var err := _config.load(path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		# B06-U11: keep the unreadable file (bindings, name) before defaults are written over it.
		var backup := path + ".unreadable"
		var copied := DirAccess.copy_absolute(path, backup)
		AppLog.warn("settings", "Could not read %s (error %d); using defaults.%s" % [path, err,
			" The file was kept as %s." % backup.get_file() if copied == OK else ""])
	for hidden_id in ProjectSettings.get_setting("settings_ui/hidden", PackedStringArray()):
		_hidden[str(hidden_id)] = true
	_migrate()
	SettingsSchema.register_all(self)
	# B06-U01: keys that MFT does not register are kept (a game registers its own settings later,
	# also in MFT's sections); MFT's own renamed keys are converted by _migrate.
	var stored_name := str(_config.get_value("player", "name", ""))
	var clean_name := TextRules.sanitize_player_name(stored_name)
	if not TextRules.is_valid_player_name(clean_name):
		_config.set_value("player", "name", "Player%04d" % (randi() % 10000))
		_mark_dirty()
	elif clean_name != stored_name:
		_config.set_value("player", "name", clean_name)  # B06-U12: a hand-edited name is sanitized too
		_mark_dirty()
	if _dirty:
		flush()


func _exit_tree() -> void:
	flush()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_CRASH:
		flush()


# --- Registration -------------------------------------------------------------------------------

## Registers (or replaces) a setting. Keys: id "<section>/<key>" (required), category, label,
## default (value or Callable returning it), type (TYPE_BOOL/TYPE_INT/TYPE_FLOAT/TYPE_STRING;
## inferred from the default), min/max/step (numbers), options (Array of allowed values or a
## Callable returning them), option_labels (Array of texts or Callable(value) -> String), format
## (slider value text, e.g. "%d%%"), display_scale (shown value = value * scale), group (sub-heading
## inside the category), help (short note under the row), apply (Callable(value), runtime effect),
## visible (bool or Callable() -> bool), widget ("auto", "none" = no generic row, e.g. values edited
## by a custom widget), resettable (default true), validate (Callable(value) -> value, extra check).
func define(def: Dictionary) -> void:
	var id := str(def.get("id", ""))
	if id.count("/") != 1:
		push_error("Settings.define: id must be <section>/<key>: '%s'" % id)
		return
	if not def.has("type"):
		def.type = typeof(_resolve_default(def))
		if def.type == TYPE_NIL:
			def.type = TYPE_STRING
	def.id = id
	if not _defs.has(id):
		_order.append(id)
	_defs[id] = def
	_cache.erase(id)
	# Invalid stored values are replaced by the default now (logged once), not on every read.
	var section := id.get_slice("/", 0)
	var key := id.get_slice("/", 1)
	if _config.has_section_key(section, key):
		var stored: Variant = _config.get_value(section, key)
		var valid: Variant = _validate(def, stored)
		if valid == null:
			AppLog.warn("settings", "Invalid value for %s; using the default." % id)
			_config.erase_section_key(section, key)
			_mark_dirty()
		elif typeof(valid) != typeof(stored) or valid != stored:
			_config.set_value(section, key, valid)
			_mark_dirty()


## Adds a settings category (menu tab) for a game. after = id of the category it follows ("" = last).
func add_category(id: String, label: String, after: String = "") -> void:
	for c in categories:
		if c.id == id:
			return
	var index := categories.size()
	for i in categories.size():
		if categories[i].id == after:
			index = i + 1
	categories.insert(index, {id = id, label = label})


func has_setting(id: String) -> bool:
	return _defs.has(id)


func definition(id: String) -> Dictionary:
	return _defs.get(id, {})


## Registered ids of a category in registration order.
func ids_in(category: String) -> Array[String]:
	var result: Array[String] = []
	for id in _order:
		if str(_defs[id].get("category", "")) == category:
			result.append(id)
	return result


## Called when a category is reset (Reset Defaults) or on Reset All Settings: for values that are
## not registered settings (keybinds, controller bindings).
func add_reset_hook(category: String, hook: Callable) -> void:
	if not _reset_hooks.has(category):
		_reset_hooks[category] = []
	(_reset_hooks[category] as Array).append(hook)


# --- Visibility ---------------------------------------------------------------------------------

## Hides (or shows again) a setting id or a whole category id. Project setting settings_ui/hidden
## (PackedStringArray) hides ids/categories at startup without code. Hidden settings keep their
## stored values, defaults and validation; only the menu row disappears.
func set_hidden(id: String, hidden: bool) -> void:
	if hidden:
		_hidden[id] = true
	else:
		_hidden.erase(id)
	visibility_changed.emit()


func is_visible(id: String) -> bool:
	var def: Dictionary = _defs.get(id, {})
	if def.is_empty() or _hidden.has(id) or _hidden.has(str(def.get("category", ""))):
		return false
	var rule: Variant = def.get("visible", true)
	return bool(rule.call()) if rule is Callable else bool(rule)


func category_visible(category: String) -> bool:
	return not _hidden.has(category)


func visible_categories() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for c in categories:
		if category_visible(c.id):
			result.append(c)
	return result


# --- Values -------------------------------------------------------------------------------------

## Current value of a registered setting: pending (unconfirmed) value, else the stored value, else
## the default.
func get_setting(id: String) -> Variant:
	if _pending.has(id):
		return _pending[id]
	if _cache.has(id):
		return _cache[id]
	var def: Dictionary = _defs.get(id, {})
	if def.is_empty():
		push_error("Settings.get_setting: unknown setting '%s'" % id)
		return null
	var value: Variant = null
	var section := id.get_slice("/", 0)
	var key := id.get_slice("/", 1)
	if _config.has_section_key(section, key):
		value = _validate(def, _config.get_value(section, key))
	if value == null:
		value = _resolve_default(def)
	_cache[id] = value
	return value


func default_of(id: String) -> Variant:
	return _resolve_default(_defs.get(id, {}))


## Validates and stores a registered setting, applies it and schedules the automatic save.
## Returns the value actually stored (clamped/fallback), or null for an unknown id.
func set_setting(id: String, value: Variant) -> Variant:
	var def: Dictionary = _defs.get(id, {})
	if def.is_empty():
		push_error("Settings.set_setting: unknown setting '%s'" % id)
		return null
	var valid: Variant = _validate(def, value)
	if valid == null:
		valid = _resolve_default(def)
	_pending.erase(id)
	var changed: bool = get_setting(id) != valid or typeof(get_setting(id)) != typeof(valid)
	_config.set_value(id.get_slice("/", 0), id.get_slice("/", 1), valid)
	_cache[id] = valid
	_mark_dirty()
	if changed:
		_apply(def, valid)
		setting_changed.emit(id, valid)
	return valid


## Applies a value without storing it (display changes awaiting confirmation). get_setting()
## returns it until commit_pending() stores it or discard_pending() restores the stored value.
func set_pending(id: String, value: Variant) -> Variant:
	var def: Dictionary = _defs.get(id, {})
	if def.is_empty():
		return null
	var valid: Variant = _validate(def, value)
	if valid == null:
		valid = _resolve_default(def)
	_pending[id] = valid
	_apply(def, valid)
	setting_changed.emit(id, valid)
	return valid


func has_pending() -> bool:
	return not _pending.is_empty()


## Stores the pending values. They were applied when they became pending (set_pending), so they
## are not applied again: Keep Changes never moves or resizes the window a second time (B06-U17).
func commit_pending() -> void:
	var values := _pending.duplicate()
	_pending.clear()
	for id: String in values:
		_config.set_value(id.get_slice("/", 0), id.get_slice("/", 1), values[id])
		_cache[id] = values[id]
		setting_changed.emit(id, values[id])
	if not values.is_empty():
		_mark_dirty()


func discard_pending() -> void:
	var ids := _pending.keys()
	_pending.clear()
	for id: String in ids:
		var value: Variant = get_setting(id)
		_apply(_defs[id], value)
		setting_changed.emit(id, value)


## Raw access for unregistered sections. Registered ids are routed through set_setting().
func get_value(section: String, key: String, default: Variant) -> Variant:
	var id := section + "/" + key
	if _defs.has(id):
		return get_setting(id)
	# ConfigFile treats a null default as "no default" and logs an error for missing keys.
	return _config.get_value(section, key, default) if _config.has_section_key(section, key) else default


func set_value(section: String, key: String, value: Variant) -> void:
	var id := section + "/" + key
	if _defs.has(id):
		set_setting(id, value)
		return
	_config.set_value(section, key, value)
	_mark_dirty()


func erase_value(section: String, key: String) -> void:
	if _config.has_section_key(section, key):
		_config.erase_section_key(section, key)
		_cache.erase(section + "/" + key)
		_mark_dirty()


# --- Reset --------------------------------------------------------------------------------------

## Reset Defaults of one category: its resettable registered settings and its reset hooks only.
func reset_category(category: String) -> void:
	_applying_reset = true
	for id in ids_in(category):
		if bool(_defs[id].get("resettable", true)):
			_pending.erase(id)
			set_setting(id, _resolve_default(_defs[id]))
	for hook: Callable in _reset_hooks.get(category, []):
		hook.call()
	_applying_reset = false
	AppLog.info("settings", "Reset defaults: %s." % category)


## Reset All Settings (after the player confirmed): every category.
func reset_all() -> void:
	for c in categories:
		reset_category(c.id)


func is_resetting() -> bool:
	return _applying_reset


# --- Saving -------------------------------------------------------------------------------------

## Save Settings button: validates every registered value, writes now and reports the result.
## Returns false when the file could not be written (the caller shows the error; nothing claims
## success).
func save_now() -> bool:
	for id in _order:
		_cache.erase(id)
		get_setting(id)  # re-validates; invalid stored values were already replaced in define()
	_dirty = true
	return _write(true)


## Writes pending changes immediately (exit, crash notification, tests).
func flush() -> void:
	if _dirty:
		_write(false)


## Legacy name kept for callers that want an immediate write.
func save() -> void:
	_dirty = true
	_write(false)


func _mark_dirty() -> void:
	_dirty = true
	if _save_timer and _save_timer.is_inside_tree():
		_save_timer.start()


func _write(explicit: bool) -> bool:
	_save_timer.stop()
	_config.set_value("meta", "version", CONFIG_VERSION)
	var err := _config.save(path)
	last_save_ok = err == OK
	if err != OK:
		AppLog.error("settings", "Could not save %s (error %d)." % [path, err])
	else:
		_dirty = false
	saved.emit(last_save_ok, explicit)
	return last_save_ok


# --- Player name --------------------------------------------------------------------------------

func get_player_name() -> String:
	return str(_config.get_value("player", "name", "Player"))


## Validates, sanitizes and saves a new display name. Returns "" or a user-facing error.
func set_player_name(raw: String) -> String:
	var clean := TextRules.sanitize_player_name(raw)
	if not TextRules.is_valid_player_name(clean):
		return "Names need at least %d letters or digits." % TextRules.NAME_MIN_LENGTH
	if clean != get_player_name():
		set_value("player", "name", clean)
		player_name_changed.emit(clean)
	return ""


# --- Validation ---------------------------------------------------------------------------------

func _resolve_default(def: Dictionary) -> Variant:
	var value: Variant = def.get("default")
	return value.call() if value is Callable else value


func options_of(id: String) -> Array:
	var def: Dictionary = _defs.get(id, {})
	var options: Variant = def.get("options", [])
	if options is Callable:
		options = options.call()
	return Array(options)


## Text shown for an option value.
func option_label(id: String, value: Variant) -> String:
	var def: Dictionary = _defs.get(id, {})
	var labels: Variant = def.get("option_labels", null)
	if labels is Callable:
		return str(labels.call(value))
	if labels is Array:
		var index := options_of(id).find(value)
		if index >= 0 and index < (labels as Array).size():
			return str(labels[index])
	return str(value)


## Returns the value converted to the setting's type and constrained to its range/options, or null
## when it cannot be used (wrong type, unknown option).
func _validate(def: Dictionary, value: Variant) -> Variant:
	if value == null:
		return null
	var result: Variant
	match int(def.get("type", TYPE_STRING)):
		TYPE_BOOL:
			if typeof(value) == TYPE_BOOL:
				result = value
			elif typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				result = value != 0
			else:
				return null
		TYPE_INT, TYPE_FLOAT:
			if typeof(value) == TYPE_STRING and (value as String).is_valid_float():
				value = (value as String).to_float()
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
				return null
			var number := float(value)
			if is_nan(number) or is_inf(number):
				return null
			if def.has("min"):
				number = maxf(number, float(def.min))
			if def.has("max"):
				number = minf(number, float(def.max))
			result = int(round(number)) if int(def.type) == TYPE_INT else number
		_:
			if typeof(value) not in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT]:
				return null
			result = str(value)
	if def.has("options") and int(def.get("type")) != TYPE_BOOL:
		var options: Variant = def.options
		if options is Callable:
			options = options.call()
		if not Array(options).has(result):
			# Numbers stored as floats by older files still match integer options.
			if typeof(result) == TYPE_FLOAT and Array(options).has(int(result)):
				result = int(result)
			else:
				return null
	var extra: Variant = def.get("validate", null)
	if extra is Callable:
		result = extra.call(result)
	return result


func _apply(def: Dictionary, value: Variant) -> void:
	var apply: Variant = def.get("apply", null)
	if apply is Callable and (apply as Callable).is_valid():
		apply.call(value)


# --- Versions, migration and obsolete keys ------------------------------------------------------

## Converts files written by earlier versions. Version 1 (Batch 01–04, no [meta] version):
## [controls] look_sensitivity_x/y (radians per pixel) became mouse_sensitivity_x/y (multiplier of
## PlayerConfig.mouse_sensitivity); [controls] push_to_talk moved to [keybinds]; [camera] head_bob /
## landing_effect (on/off) became gameplay/head_bob and gameplay/screen_shake (intensity).
func _migrate() -> void:
	var version := int(_config.get_value("meta", "version", 1 if _config.get_sections().size() > 0 else CONFIG_VERSION))
	if version >= CONFIG_VERSION:
		return
	if version < 2:
		var base := PlayerConfig.load_default().mouse_sensitivity
		for axis in ["x", "y"]:
			if _config.has_section_key("controls", "look_sensitivity_" + axis):
				var old := float(_config.get_value("controls", "look_sensitivity_" + axis))
				_config.set_value("controls", "mouse_sensitivity_" + axis, old / base if base > 0.0 else 1.0)
				_config.erase_section_key("controls", "look_sensitivity_" + axis)
		if _config.has_section_key("controls", "push_to_talk"):
			var ptt: Variant = _config.get_value("controls", "push_to_talk")
			_config.erase_section_key("controls", "push_to_talk")
			if typeof(ptt) == TYPE_DICTIONARY and not (ptt as Dictionary).is_empty():
				var code := "key:%d" % int(ptt.get("code", 0)) if ptt.get("kind") == "key" else "mouse:%d" % int(ptt.get("code", 0))
				_config.set_value("keybinds", "push_to_talk", [code, ""])
		if _config.has_section_key("camera", "head_bob") and not bool(_config.get_value("camera", "head_bob")):
			_config.set_value("gameplay", "head_bob", 0.0)
		if _config.has_section_key("camera", "landing_effect") and not bool(_config.get_value("camera", "landing_effect")):
			_config.set_value("gameplay", "screen_shake", 0.0)
	AppLog.info("settings", "Settings file converted from version %d to %d." % [version, CONFIG_VERSION])
	_mark_dirty()
