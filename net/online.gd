extends Node
## Autoload "Online": owns the network provider chosen by project setting online/provider,
## starts initialization + sign-in at launch, relays status and offers retry.
##
## Always creates a provider object, so callers never see null. The EOS provider script is
## loaded only after confirming the EOSG GDExtension is loaded: if its DLL (or a dependency such
## as the Visual C++ runtime) is missing, every script using EOS classes fails to compile, so the
## failure is reported here instead, with the missing files listed.
## Development override per instance: `-- --provider=eos|enet|none`.

signal status_changed(status: NetworkProvider.Status, message: String)

const EOS_PROVIDER_SCRIPT := "res://net/eos/eos_provider.gd"
## Files that must sit next to the exported exe for EOS to load (checked only for diagnostics).
const EOS_RUNTIME_FILES: PackedStringArray = [
	"libeosg.windows.template_release.x86_64.dll", "EOSSDK-Win64-Shipping.dll",
	"vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll",
]

var provider: NetworkProvider
## False when the provider cannot work in this process at all (retrying cannot help).
var can_retry := true


func _ready() -> void:
	var provider_name := str(Product.online("provider", "eos"))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--provider=") or arg.begins_with("--reservation-sec="):
			if not Product.developer_mode():
				AppLog.warn("online", "Ignored %s: development options need `-- --dev-tools` in an exported game." % arg.get_slice("=", 0))
			elif arg.begins_with("--provider="):
				provider_name = arg.get_slice("=", 1)  # development override (enet = local, not EOS)
	var failure := ""
	match provider_name:
		"eos":
			if is_eos_library_loaded():
				provider = (load(EOS_PROVIDER_SCRIPT) as GDScript).new()
			else:
				failure = _eos_library_failure()
		"enet":
			provider = LocalENetProvider.new()
		_:
			failure = "No network provider is configured (online/provider = \"%s\")." % provider_name
	if provider == null:
		provider = NetworkProvider.new()
		provider.label = "%s (unavailable)" % provider_name.to_upper()
		can_retry = false
	provider.name = "Provider"
	add_child(provider)
	provider.status_changed.connect(_on_provider_status)
	AppLog.info("online", "Provider: %s." % provider.get_provider_name())
	if failure != "":
		AppLog.error("online", failure)
		provider._set_status(NetworkProvider.Status.FAILED, failure)
	elif Profile.is_locked_elsewhere:
		provider._set_status(NetworkProvider.Status.FAILED, Profile.startup_error)
	else:
		provider.start()


func _exit_tree() -> void:
	if provider:
		provider.shutdown()


func retry() -> void:
	if not can_retry or Profile.is_locked_elsewhere:
		return
	if provider.status == NetworkProvider.Status.FAILED or provider.status == NetworkProvider.Status.OFFLINE:
		provider.start()


func is_ready() -> bool:
	return provider != null and provider.is_ready()


func local_user_id() -> String:
	return provider.local_user_id if provider else ""


## User-facing reason why online play is unavailable ("" when signed in).
func unavailable_reason() -> String:
	if is_ready():
		return ""
	if provider.status == NetworkProvider.Status.INITIALIZING or provider.status == NetworkProvider.Status.AUTHENTICATING:
		return "Still signing in to online services. Wait a moment and try again."
	return provider.status_message if provider.status_message != "" else "Online services are not available."


static func is_eos_library_loaded() -> bool:
	return Engine.has_singleton("IEOS") and ClassDB.class_exists("EOSGMultiplayerPeer")


func _eos_library_failure() -> String:
	var missing := PackedStringArray()
	if not OS.has_feature("editor"):
		var dir := OS.get_executable_path().get_base_dir()
		for file in EOS_RUNTIME_FILES:
			if not FileAccess.file_exists(dir.path_join(file)):
				missing.append(file)
	var detail := ("Missing next to %s: %s." % [OS.get_executable_path().get_file(), ", ".join(missing)]) if not missing.is_empty() \
			else "A required DLL could not be loaded (see the log file)."
	return "The online services library (EOS) failed to load, so online play is unavailable. %s Re-extract the complete game folder; if it still fails, install the Microsoft Visual C++ Redistributable 2015-2022 (x64)." % detail


func _on_provider_status(status: NetworkProvider.Status, message: String) -> void:
	status_changed.emit(status, message)
