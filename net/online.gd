extends Node
## Autoload "Online": owns the network provider chosen by project setting online/provider,
## starts initialization + sign-in at launch, relays status and offers retry.

signal status_changed(status: NetworkProvider.Status, message: String)

var provider: NetworkProvider


func _ready() -> void:
	var provider_name := str(Product.online("provider", "eos"))
	for arg in OS.get_cmdline_user_args():
		if arg == "--provider=enet":
			provider_name = "enet"  # development-only local transport, see LocalENetProvider
	match provider_name:
		"eos":
			provider = EOSProvider.new()
		"enet":
			provider = LocalENetProvider.new()
		_:
			provider = NetworkProvider.new()
	provider.name = "Provider"
	add_child(provider)
	provider.status_changed.connect(_on_provider_status)
	AppLog.info("online", "Provider: %s." % provider.get_provider_name())
	if Profile.is_locked_elsewhere:
		provider._set_status(NetworkProvider.Status.FAILED, Profile.startup_error)
	else:
		provider.start()


func _exit_tree() -> void:
	if provider:
		provider.shutdown()


func retry() -> void:
	if Profile.is_locked_elsewhere:
		return
	if provider.status == NetworkProvider.Status.FAILED or provider.status == NetworkProvider.Status.OFFLINE:
		provider.start()


func is_ready() -> bool:
	return provider != null and provider.is_ready()


func local_user_id() -> String:
	return provider.local_user_id if provider else ""


func _on_provider_status(status: NetworkProvider.Status, message: String) -> void:
	status_changed.emit(status, message)
