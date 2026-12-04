class_name TextRules
extends RefCounted
## Shared validation for user-entered text. Used locally and by the host for text received
## from clients (never trust client-side sanitizing).

const NAME_MIN_LENGTH := 2
const NAME_MAX_LENGTH := 16

static var _name_disallowed := RegEx.create_from_string("[^\\p{L}\\p{N} _.'\\-]")
static var _whitespace := RegEx.create_from_string("\\s+")
static var _control := RegEx.create_from_string("[\\p{Cc}\\p{Cf}]")
## Line and paragraph separators (U+2028/U+2029): not matched by \s here, but a RichTextLabel
## still breaks lines at them (B06-S06: forged chat lines).
static var _separators := RegEx.create_from_string("[\\p{Zl}\\p{Zp}]")


## Letters, digits, space and _ . - ' only; whitespace collapsed; at most NAME_MAX_LENGTH.
static func sanitize_player_name(raw: String) -> String:
	var clean := _whitespace.sub(_name_disallowed.sub(raw, "", true), " ", true).strip_edges()
	return clean.left(NAME_MAX_LENGTH).strip_edges()


static func is_valid_player_name(clean: String) -> bool:
	return clean.length() >= NAME_MIN_LENGTH


## Removes control/format characters, collapses whitespace and truncates. Rendering must still
## treat the result as plain text (no BBCode parsing).
static func sanitize_chat(raw: String, max_length: int) -> String:
	var clean := _whitespace.sub(_control.sub(_separators.sub(raw, " ", true), "", true), " ", true).strip_edges()
	return clean.left(max_length).strip_edges()
