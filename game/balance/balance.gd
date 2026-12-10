class_name Balance
extends RefCounted
## Access to the active BalanceConfig (docs/features/progression.md "Balance configuration").
## Loaded once from project setting game/balance_config and validated; an invalid or missing file
## logs an error and uses the built-in defaults, so every peer of one build agrees. Gameplay code
## reads values only through Balance.active(); developer overrides go through developer tools.

const DEFAULT_PATH := "res://game/balance/default_balance.tres"

static var _active: BalanceConfig
static var _fingerprint := ""


static func active() -> BalanceConfig:
	if _active == null:
		_active = _load()
		_fingerprint = _active.fingerprint()
	return _active


## Identity of the active configuration's values (join handshake, F3, startup log).
static func fingerprint() -> String:
	active()
	return _fingerprint


## "BALANCE.md r2 (2026-12-07) · 1a2b3c4d5e6f" for diagnostics.
static func describe() -> String:
	return "%s · %s" % [active().revision, fingerprint()]


static func _load() -> BalanceConfig:
	var path := str(ProjectSettings.get_setting("game/balance_config", DEFAULT_PATH))
	var config := load(path) as BalanceConfig if ResourceLoader.exists(path) else null
	if config == null:
		AppLog.error("balance", "Balance configuration missing at %s; using the built-in defaults." % path)
		return BalanceConfig.new()
	var errors := config.validate()
	if not errors.is_empty():
		AppLog.error("balance", "Balance configuration %s is invalid; using the built-in defaults: %s" % [path, "; ".join(errors)])
		return BalanceConfig.new()
	return config


## Tests and developer tools only: replace the active configuration (null = reload from disk).
static func override_for_tests(config: BalanceConfig) -> void:
	_active = config
	_fingerprint = config.fingerprint() if config != null else ""
