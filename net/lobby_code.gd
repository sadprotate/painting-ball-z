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


## Provider lobby ID for a code: alphanumeric game prefix + code (e.g. MFT + 7K2QP9).
static func lobby_id_for(code: String) -> String:
	var prefix := RegEx.create_from_string("[^A-Z0-9]").sub(Product.game_name().to_upper(), "", true).left(12)
	return (prefix if prefix != "" else "GAME") + code
