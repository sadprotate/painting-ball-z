## Headless check that the EOSG GDExtension loads in this Godot build.
## Run: godot --headless --path . -s res://tests/eosg_smoke_test.gd
extends SceneTree

func _init() -> void:
	var checks := {
		"IEOS singleton": Engine.has_singleton("IEOS"),
		"EOSGMultiplayerPeer": ClassDB.class_exists("EOSGMultiplayerPeer"),
		"EOSGLobbySearch": ClassDB.class_exists("EOSGLobbySearch"),
		"EOSGLobbyModification": ClassDB.class_exists("EOSGLobbyModification"),
	}
	var ok := true
	for name: String in checks:
		print("%s: %s" % [name, "OK" if checks[name] else "MISSING"])
		ok = ok and checks[name]
	print("EOSG smoke test: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
