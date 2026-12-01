class_name EOSConfig
extends RefCounted
## Loads and validates the EOS client credentials file (path: project setting
## online/eos_credentials_path). Never logs or returns values inside error messages.

const KEYS: PackedStringArray = ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
const LABELS := {
	"product_id": "Product ID", "sandbox_id": "Sandbox ID", "deployment_id": "Deployment ID",
	"client_id": "Client ID", "client_secret": "Client Secret",
}
const PLACEHOLDER_PREFIX := "YOUR_"


## Returns {ok: bool, error: String, values: Dictionary}.
static func load_from(path: String) -> Dictionary:
	var file_hint := "Copy config/eos_credentials.example.cfg to %s and fill in the five values." % path.get_file()
	if not FileAccess.file_exists(path):
		return _fail("EOS credentials file not found (%s). %s" % [path, file_hint])
	var config := ConfigFile.new()
	var err := config.load(path)
	if err != OK:
		return _fail("EOS credentials file %s could not be read (error %d)." % [path, err])
	var values := {}
	var problems := PackedStringArray()
	var format := RegEx.create_from_string("^[A-Za-z0-9_+/=.-]{5,128}$")
	for key in KEYS:
		var value := str(config.get_value("eos", key, "")).strip_edges()
		if value == "" or value.begins_with(PLACEHOLDER_PREFIX):
			problems.append("%s is missing" % LABELS[key])
		elif format.search(value) == null:
			problems.append("%s has an unexpected format" % LABELS[key])
		values[key] = value
	if not problems.is_empty():
		return _fail("EOS configuration invalid: %s. Edit %s." % [", ".join(problems), path])
	return {ok = true, error = "", values = values}


static func _fail(message: String) -> Dictionary:
	return {ok = false, error = message, values = {}}
