extends Node
## Autoload "Profile": selects the local data profile (settings + EOS identity cache) and guards it
## with a lock file so two running instances never share one identity.
##
## Players always use the default profile in user://.
## Developers start extra instances with isolated identities:
##   <exe> -- --profile=dev2      fixed profile in user://dev_profiles/dev2/
##   <exe> -- --profile=auto      first free profile dev1..dev8
## Profile names: 1-16 characters, a-z 0-9 _ -.

const ARG_PREFIX := "--profile="
const AUTO := "auto"
const AUTO_COUNT := 8
const LOCK_FILE := "instance.lock"
## The owner rewrites the lock this often; a lock older than LOCK_STALE_SEC is from a dead instance.
## (OS.is_process_running only sees processes Godot launched itself, so PIDs cannot be checked.)
const LOCK_REFRESH_SEC := 2.0
const LOCK_STALE_SEC := 6.0

## "" means the default player profile.
var profile_name := ""
## Directory holding this profile's settings and EOS cache (user:// path, trailing slash).
var data_dir := "user://"
## Set when the chosen profile is already owned by another running instance.
var is_locked_elsewhere := false
## User-facing startup problem with the profile selection, "" if none.
var startup_error := ""

var _owns_lock := false


func _enter_tree() -> void:
	var requested := _requested_profile()
	if requested == AUTO:
		_select_auto()
	elif requested == "" or _is_valid_name(requested):
		_select(requested)
	else:
		startup_error = "Invalid profile name \"%s\" (use 1-16 of a-z 0-9 _ -). Using the default profile." % requested
		_select("")
	AppLog.info("profile", "Using profile '%s' at %s%s" % [
		display_name(), data_dir, " (LOCKED by another instance)" if is_locked_elsewhere else ""])
	if _owns_lock:
		var timer := Timer.new()
		timer.wait_time = LOCK_REFRESH_SEC
		timer.timeout.connect(_write_lock)
		add_child(timer)
		timer.start()


func _exit_tree() -> void:
	if _owns_lock:
		DirAccess.remove_absolute(_lock_path())
		_owns_lock = false


func display_name() -> String:
	return profile_name if profile_name != "" else "default"


func is_dev_profile() -> bool:
	return profile_name != ""


func settings_path() -> String:
	return data_dir.path_join("settings.cfg")


## Absolute path for the EOS SDK cache (holds this profile's device credentials).
func eos_cache_dir() -> String:
	return ProjectSettings.globalize_path(data_dir.path_join("eos_cache"))


func _requested_profile() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(ARG_PREFIX):
			return arg.substr(ARG_PREFIX.length()).strip_edges().to_lower()
	return ""


func _is_valid_name(value: String) -> bool:
	var re := RegEx.create_from_string("^[a-z0-9_-]{1,16}$")
	return value != AUTO and re.search(value) != null


func _select_auto() -> void:
	for i in range(1, AUTO_COUNT + 1):
		var candidate := "dev%d" % i
		if not _is_locked(_dir_for(candidate).path_join(LOCK_FILE)):
			_select(candidate)
			return
	startup_error = "All %d automatic development profiles are in use." % AUTO_COUNT
	_select("dev%d" % AUTO_COUNT)


func _select(name: String) -> void:
	profile_name = name
	data_dir = _dir_for(name)
	DirAccess.make_dir_recursive_absolute(data_dir)
	if _is_locked(_lock_path()):
		is_locked_elsewhere = true
		if startup_error == "":
			startup_error = "Another running instance already uses the '%s' profile (same identity). Close it, or start this instance with -- --profile=auto." % display_name()
		return
	_owns_lock = _write_lock()


func _dir_for(name: String) -> String:
	return "user://" if name == "" else "user://dev_profiles/%s/" % name


func _lock_path() -> String:
	return data_dir.path_join(LOCK_FILE)


func _write_lock() -> bool:
	var file := FileAccess.open(_lock_path(), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("%d %f" % [OS.get_process_id(), Time.get_unix_time_from_system()])
	file.close()
	return true


func _is_locked(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parts := FileAccess.get_file_as_string(path).split(" ")
	if parts.size() < 2 or parts[0].to_int() == OS.get_process_id():
		return false
	return Time.get_unix_time_from_system() - parts[1].to_float() < LOCK_STALE_SEC
