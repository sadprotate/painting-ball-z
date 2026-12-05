class_name LobbyCode
extends RefCounted
## Short, readable lobby codes (Crockford base32: no I, L, O, U). Input is forgiving:
## lowercase, spaces and dashes are accepted; O/I/L are read as 0/1/1.
## The code is embedded in the provider lobby ID, so resolving a code needs no extra service.

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


static func generate(length: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var code := ""
	for i in length:
		code += ALPHABET[rng.randi_range(0, ALPHABET.length() - 1)]
	return code


static func normalize(raw: String) -> String:
	var code := raw.strip_edges().to_upper().replace(" ", "").replace("-", "")
	return code.replace("O", "0").replace("I", "1").replace("L", "1")


## Returns "" if valid, otherwise a user-facing reason. Expects a normalized code.
static func validate(code: String, length: int) -> String:
	if code.length() != length:
		return "Lobby codes have %d characters." % length
	for c in code:
		if not ALPHABET.contains(c):
			return "\"%s\" is not used in lobby codes (letters and digits only, no U)." % c
	return ""


## Provider lobby ID for a code: alphanumeric application-ID prefix + code (e.g. MFT + 7K2QP9).
static func lobby_id_for(code: String) -> String:
	var prefix := RegEx.create_from_string("[^A-Z0-9]").sub(Product.app_id().to_upper(), "", true).left(12)
	return (prefix if prefix != "" else "GAME") + code


## Log form of a lobby code or code-derived lobby ID (B06-O01, streamer safety): a short tag that is
## the same on every PC for the same lobby (logs can be matched) but does not reveal the code.
static func log_tag(code_or_id: String) -> String:
	if code_or_id == "":
		return "(none)"
	var prefix := lobby_id_for("")
	var code := code_or_id.substr(prefix.length()) if code_or_id.begins_with(prefix) and code_or_id.length() > prefix.length() else code_or_id
	return "#" + code.sha256_text().left(6)
