## Headless unit checks for product config, EOS credential validation and name sanitizing.
## Run: godot --headless --path . -s res://tests/core_config_test.gd
extends SceneTree

var _failures := 0


func _init() -> void:
	# Painting Ball Z identity (PBZ-00 initialization; architecture.md "Product configuration").
	_check("game name", Product.game_name() == "Painting Ball Z")
	_check("internal app id separate from the display name (MFT Batch 06 Task 48)", Product.app_id() == "PBZ")
	_check("studio", Product.studio_name() == "Sad Dev")
	_check("Batch 02 game version", Product.version() == "0.0.2" and Product.numeric_version() == "0.0.2.0")
	_check("template origin recorded", Product.template_origin() == "MFT 1.1.0")
	_check("executable name", Product.executable_name() == "PBZ")
	_check("network protocol 6 (PBZ-010: teleport RPC and player state changed)", Product.protocol_version() == 6)
	_check("data namespace fixed, independent of the display name", bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false))
		and OS.get_user_data_dir().replace("\\", "/").ends_with("Sad Dev/PBZ"))
	_check("data namespace not MFT's or O.N.L.Y.'s", not OS.get_user_data_dir().replace("\\", "/").ends_with("app_userdata/MFT")
		and not OS.get_user_data_dir().replace("\\", "/").ends_with("Sad Dev/ONLY"))
	_check("lobby ID prefix is the PBZ app id", LobbyCode.lobby_id_for("7K2QP9") == "PBZ7K2QP9")
	_check("window title", Product.title() == "Painting Ball Z 0.0.2")
	_check("version set", Product.version() != "" and Product.version() != "0.0.0")
	_check("numeric version 4 parts", Product.numeric_version().split(".").size() == 4)
	_check("protocol >= 1", Product.protocol_version() >= 1)
	_check("max players 1..8", Product.max_players() >= 1 and Product.max_players() <= 8)
	var missing := EOSConfig.load_from("res://config/does_not_exist.cfg")
	_check("missing credentials rejected", not missing.ok and missing.error.contains("not found"))
	var example := EOSConfig.load_from("res://config/eos_credentials.example.cfg")
	_check("placeholder credentials rejected", not example.ok and example.error.contains("Product ID is missing"))
	_check("placeholder value not echoed", not example.error.contains("YOUR_"))
	_check("name trims/collapses", TextRules.sanitize_player_name("  Ann   Lee  ") == "Ann Lee")
	_check("name strips markup", TextRules.sanitize_player_name("[b]Bob[/b]<i>") == "bBobbi")
	_check("name keeps unicode letters", TextRules.sanitize_player_name("Zoë-Ł_1") == "Zoë-Ł_1")
	_check("name max length", TextRules.sanitize_player_name("abcdefghijklmnopqrstuvwxyz").length() == 16)
	_check("chat strips control chars", TextRules.sanitize_chat("hi" + char(7) + char(0x200B) + "there\n  you", 200) == "hithere you")
	_check("chat max length", TextRules.sanitize_chat("x".repeat(300), 200).length() == 200)
	print("core_config_test: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(label: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s: %s" % [label, "OK" if ok else "FAILED"])
