class_name SeedLibrary
extends RefCounted
## PBZ-090 (GAME.md §9.4, PROCEDURAL_GENERATION.md §12, GEN-03; generation.md "Seed library"):
## this player's persistent seed library: saved arenas (portable descriptor tokens) with a label,
## a favorite flag, the time saved and display metadata, in one versioned file per profile
## (`seed_library.json` in the profile folder, Profile.data_dir; no secrets, no code: plain JSON
## read through a strict validator).
##
## Every entry keeps the whole canonical descriptor as its `PBZ-` token (GenDescriptor: seed,
## generator version, generation profile and digest, the original generation player count and,
## when saved from an arena, its resolution), so reuse never depends on the current roster or
## settings: compat() says whether it reproduces exactly (same generator version and profile and
## enough spawns for the roster) or only seeds a new generation, labelled as such.
##
## Loading never loses data silently and never runs forever:
##   - a missing file is an empty library (an interrupted save is recovered from its finished
##     temporary file); a file that cannot be opened now is left alone and the library is
##     read-only until the next load;
##   - an unreadable file (not JSON, another format, too large, a schema with no migration path)
##     is kept under another name and a new library starts, with a notice (`problem`);
##   - entries that fail validation are skipped and counted, and the original file is kept as a
##     copy before anything is written again;
##   - a file from an older schema is migrated step by step (`migrations`; schema 1 is the first,
##     so none exists yet), its original kept as a copy;
##   - a file from a newer schema (a newer Painting Ball Z) is read as far as it validates and is
##     read-only: it is never overwritten.
## Saving writes a temporary file and then replaces the library file.
##
## PBZ-091 operations (save, rename, favorite, delete, copy, export, import) save at once and undo
## their change when the save fails; the screens are PBZ-138 and PBZ-141.

signal changed

const FILE := "seed_library.json"
const FORMAT := "pbz-seed-library"
## The stored layout's version: raise it with every change of the layout and add the step from the
## previous layout to `migrations` (Callable(data: Dictionary) -> Dictionary of the next schema).
const SCHEMA := 1
const MAX_ENTRIES := 500
const MAX_FILE_BYTES := 1 << 20
const MAX_LABEL := 40
const MAX_ID := 24
const ID_BYTES := 6
## Pasted text accepted by an import (PBZ-091): lines and characters.
const IMPORT_MAX_LINES := 100
const IMPORT_MAX_CHARS := 32768
## A random map in a rotation built from entries (rotation_slots).
const RANDOM_SLOT := "random"
## Display metadata kept with an entry: key -> [type, min, max] (strings: max length). Anything
## else is dropped.
const META_FIELDS := {
	biome = [TYPE_STRING, 0, 32], family = [TYPE_STRING, 0, 32], size = [TYPE_FLOAT, 0.0, 100000.0],
	gravity = [TYPE_FLOAT, 0.0, 1000.0], spawns = [TYPE_INT, 0, 8],
}

static var _shared: SeedLibrary
static var _id_pattern := RegEx.create_from_string("^[0-9a-z]{4,24}$")

## The library file (tests use their own).
var path := ""
## Entries in their saved order: {id, label, token, favorite, saved (unix s), meta}.
var entries: Array[Dictionary] = []
## Steps from older schemas (see SCHEMA).
var migrations: Dictionary = {}
var max_entries := MAX_ENTRIES
## Load outcome: loaded at least once; a newer file (never overwritten); the player-facing notice
## ("" = none); entries skipped as invalid or duplicate; migrated from an older schema; the copy
## of the original file kept by this load ("" = none).
var loaded := false
var read_only := false
var problem := ""
var skipped := 0
var migrated := false
var kept_copy := ""

var _file_schema := SCHEMA  # the schema the loaded file had


## This profile's library, loaded on first use.
static func shared() -> SeedLibrary:
	if _shared == null:
		_shared = SeedLibrary.new()
		_shared.load_file()
	return _shared


func _init(file_path := "") -> void:
	path = file_path if file_path != "" else Profile.data_dir.path_join(FILE)


# --- Entries ---------------------------------------------------------------------------------------

## A new entry for `descriptor` (a request or a resolved arena): a fresh id, `label` (cleaned; the
## seed text when empty), not a favorite, saved now, display `meta` (cleaned).
static func new_entry(descriptor: GenDescriptor, label := "", meta := {}) -> Dictionary:
	var clean := clean_label(label)
	return {
		id = Crypto.new().generate_random_bytes(ID_BYTES).hex_encode(),
		label = clean if clean != "" else "Seed " + GenDescriptor.seed_text(descriptor.seed_value),
		token = descriptor.to_token(), favorite = false, saved = int(Time.get_unix_time_from_system()), meta = clean_meta(meta),
	}


## Adds a valid entry (cleaned). "" or why not: read-only, full, malformed, or its id is taken.
func add(entry: Dictionary) -> String:
	if read_only:
		return read_only_text()
	if entries.size() >= max_entries:
		return "The seed library is full (%d entries)." % max_entries
	var clean := clean_entry(entry)
	if clean.is_empty():
		return "That entry is not a valid seed."
	if index_of(str(clean.id)) >= 0:
		return "That entry is already in the library."
	entries.append(clean)
	changed.emit()
	return ""


func remove(id: String) -> bool:
	var k := index_of(id)
	if k < 0 or read_only:
		return false
	entries.remove_at(k)
	changed.emit()
	return true


func index_of(id: String) -> int:
	for k in entries.size():
		if str(entries[k].id) == id:
			return k
	return -1


func find(id: String) -> Dictionary:
	var k := index_of(id)
	return entries[k] if k >= 0 else {}


## The entry's descriptor (null only for an entry that bypassed validation).
static func descriptor_of(entry: Dictionary) -> GenDescriptor:
	return GenDescriptor.from_token(str(entry.get("token", "")))


## How the entry reproduces for `roster_count` players now (GAME.md §9.4): exactly only with the
## same generator version and profile and when the roster fits the saved arena's spawns (known
## for entries saved from an arena: meta `spawns`); otherwise a new generation from the same seed.
static func compat(entry: Dictionary, roster_count: int, profile: GenProfile = null) -> GenDescriptor.Compat:
	var d := descriptor_of(entry)
	if d == null:
		return GenDescriptor.Compat.VERSION_DIFFERS
	var meta: Dictionary = entry.get("meta", {})
	var capacity := int(meta.get("spawns", -1)) if d.is_resolved() else -1
	return d.compatibility(roster_count, capacity, profile)


static func compat_text(entry: Dictionary, roster_count: int, profile: GenProfile = null) -> String:
	return GenDescriptor.COMPAT_TEXT[compat(entry, roster_count, profile)]


func read_only_text() -> String:
	return "The seed library was saved by a newer version of Painting Ball Z, so it is read-only here."


# --- Operations (PBZ-091) -----------------------------------------------------------------------
# Each operation changes the library and saves it at once; when the save fails the change is
# undone, so memory and file never disagree. Every one returns "" or the player-facing reason.

## Saves `descriptor` (the arena being played, resolved, or a request) as a new entry: `label`
## (the seed text when empty) and, when the arena was built, display metadata from its
## `definition`. The same token already saved is not added twice: the reason names its entry.
func save_descriptor(descriptor: GenDescriptor, label := "", definition := {}) -> String:
	if descriptor == null:
		return "There is no arena to save."
	var existing := index_of_token(descriptor.to_token())
	if existing >= 0:
		return "Already saved as \u201c%s\u201d." % str(entries[existing].label)
	var entry := new_entry(descriptor, label, meta_of(definition))
	var why := add(entry)
	if why != "":
		return why
	return _commit(func() -> void: entries.remove_at(index_of(str(entry.id))))


## Renames an entry (`label` cleaned; the seed text when it is empty after cleaning).
func rename(id: String, label: String) -> String:
	var k := index_of(id)
	if k < 0:
		return "That seed is no longer in the library."
	if read_only:
		return read_only_text()
	var before := str(entries[k].label)
	var clean := clean_label(label)
	entries[k].label = clean if clean != "" else "Seed " + GenDescriptor.seed_text(descriptor_of(entries[k]).seed_value)
	changed.emit()
	return _commit(func() -> void: entries[index_of(id)].label = before)


func set_favorite(id: String, favorite: bool) -> String:
	var k := index_of(id)
	if k < 0:
		return "That seed is no longer in the library."
	if read_only:
		return read_only_text()
	var before := bool(entries[k].favorite)
	entries[k].favorite = favorite
	changed.emit()
	return _commit(func() -> void: entries[index_of(id)].favorite = before)


## Deletes an entry (the screens confirm first).
func delete(id: String) -> String:
	var k := index_of(id)
	if k < 0:
		return "That seed is no longer in the library."
	if read_only:
		return read_only_text()
	var entry := entries[k]
	remove(id)
	return _commit(func() -> void: entries.insert(mini(k, entries.size()), entry))


func index_of_token(token: String) -> int:
	for k in entries.size():
		if str(entries[k].token) == token:
			return k
	return -1


## The entries' ids for display: favorites first, then the newest; ties keep the saved order.
func ordered_ids() -> PackedStringArray:
	var order: Array[int] = []
	order.assign(range(entries.size()))
	order.sort_custom(_shown_before)
	var out := PackedStringArray()
	for k in order:
		out.append(str(entries[k].id))
	return out


func _shown_before(a: int, b: int) -> bool:
	var fa := bool(entries[a].favorite)
	var fb := bool(entries[b].favorite)
	if fa != fb:
		return fa
	var sa := int(entries[a].saved)
	var sb := int(entries[b].saved)
	return (sa > sb) if sa != sb else a < b


## Display metadata of a built arena from its definition (GeneratedArena): biome, topology
## family, diameter, gravity and spawn count; {} without a definition.
static func meta_of(definition: Dictionary) -> Dictionary:
	if definition.is_empty():
		return {}
	var topology: Variant = definition.get("topology")
	var size: Variant = definition.get("size")
	var spawns: Variant = definition.get("spawns")
	return clean_meta({
		biome = definition.get("biome"), family = (topology as Dictionary).get("family") if topology is Dictionary else null,
		size = (size as Dictionary).get("diameter") if size is Dictionary else null, gravity = definition.get("gravity", 1.0),
		spawns = (spawns as Array).size() if spawns is Array else null,
	})


# --- Rotations (PBZ-092) --------------------------------------------------------------------------

## Rotation slots (MatchOptions.set_rotation) from entries in order: each entry's descriptor bytes
## as saved; RANDOM_SLOT (or an unknown id) is a random map. At most MatchOptions.MAX_SLOTS.
func rotation_slots(ids: PackedStringArray) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	for id in ids.slice(0, MatchOptions.MAX_SLOTS):
		var d := descriptor_of(find(id)) if id != RANDOM_SLOT else null
		out.append(d.to_bytes() if d != null else PackedByteArray())
	return out


## What the host should know before starting a rotation of `ids` with `roster_count` players:
## one line per entry that would not reproduce exactly ("“Sky bridge”: more players than the
## layout's spawns: a new generation from the same seed, not a reproduction").
func rotation_warnings(ids: PackedStringArray, roster_count: int) -> PackedStringArray:
	var out := PackedStringArray()
	for id in ids.slice(0, MatchOptions.MAX_SLOTS):
		var entry := find(id)
		if entry.is_empty():
			continue
		var c := compat(entry, roster_count)
		if c != GenDescriptor.Compat.EXACT:
			out.append("\u201c%s\u201d: %s" % [str(entry.label), GenDescriptor.COMPAT_TEXT[c]])
	return out


# --- Copy and import ----------------------------------------------------------------------------

## The text that shares one arena: its token, which carries the whole descriptor. A seed copy
## never contains anything else (no lobby code, no player data).
static func copy_text(descriptor: GenDescriptor) -> String:
	return descriptor.to_token() if descriptor != null else ""


## Copies the arena's token to the clipboard. "" or why not.
static func copy_to_clipboard(descriptor: GenDescriptor) -> String:
	var text := copy_text(descriptor)
	if text == "":
		return "There is no arena to copy."
	DisplayServer.clipboard_set(text)
	return ""


## Several entries as shareable text: one line per entry, its token then its label.
func export_text(ids: PackedStringArray) -> String:
	var lines := PackedStringArray()
	for id in ids:
		var entry := find(id)
		if not entry.is_empty():
			lines.append("%s %s" % [str(entry.token), str(entry.label)])
	return "\n".join(lines)


## What pasted text means (nothing is saved): a list of
## {descriptor, label, exact, note} or {line, error} per line.
##   - A line with a `PBZ-` token is that exact descriptor; the rest of the line is the label.
##   - A single line without a token is a seed (seed code, number or phrase: GenDescriptor.parse_seed)
##     generated with this version's settings for `players`; `exact` is false and `note` says so,
##     since a bare seed cannot claim to reproduce an arena made with other settings.
## At most IMPORT_MAX_LINES lines and IMPORT_MAX_CHARS characters.
static func parse_import(text: String, players: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if text.length() > IMPORT_MAX_CHARS:
		out.append({line = 0, error = "The text is too long to import (at most %d characters)." % IMPORT_MAX_CHARS})
		return out
	var lines := PackedStringArray()
	for raw in text.replace("\r", "\n").split("\n", false):
		var line := raw.replace("\t", " ").strip_edges()
		if line != "":
			lines.append(line)
	if lines.size() > IMPORT_MAX_LINES:
		out.append({line = 0, error = "Too many lines to import (at most %d)." % IMPORT_MAX_LINES})
		return out
	if lines.is_empty():
		out.append({line = 0, error = "Paste a seed token or type a seed."})
		return out
	for n in lines.size():
		var line := lines[n]
		var cut := line.find(" ")
		var word := line if cut < 0 else line.substr(0, cut)
		if word.to_upper().begins_with(GenDescriptor.TOKEN_PREFIX):
			var why := GenDescriptor.token_error(word)
			if why != "":
				out.append({line = n + 1, error = "Line %d: %s." % [n + 1, why]})
				continue
			out.append({descriptor = GenDescriptor.from_token(word), label = clean_label(line.substr(cut + 1)) if cut >= 0 else "", exact = true, note = ""})
		elif lines.size() == 1:
			var value := GenDescriptor.parse_seed(line)
			if value < 0:
				out.append({line = 1, error = "That is neither a seed token nor a seed (at most %d characters)." % GenDescriptor.MAX_PHRASE})
				continue
			var count := clampi(players, GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS)
			out.append({descriptor = GenDescriptor.create(value, count), label = "", exact = false,
				note = "A seed without a token uses this version's generation settings for %d players: it reproduces an arena only if that arena was made the same way." % count})
		else:
			out.append({line = n + 1, error = "Line %d has no seed token." % (n + 1)})
	return out


## Imports pasted text into the library (parse_import): every valid new line becomes an entry and
## the library is saved once. Returns {added: [ids], duplicates: [labels of the entries already
## saved], errors: [texts], notes: [texts]}; nothing is added when the save fails (the error says why).
func import_text(text: String, players: int) -> Dictionary:
	var added := PackedStringArray()
	var duplicates := PackedStringArray()
	var errors := PackedStringArray()
	var notes := PackedStringArray()
	for item in parse_import(text, players):
		if item.has("error"):
			errors.append(str(item.error))
			continue
		var descriptor: GenDescriptor = item.descriptor
		var existing := index_of_token(descriptor.to_token())
		if existing >= 0:
			duplicates.append(str(entries[existing].label))
			continue
		var entry := new_entry(descriptor, str(item.label))
		var why := add(entry)
		if why != "":
			errors.append(why)
			if read_only or entries.size() >= max_entries:
				break
			continue
		added.append(str(entry.id))
		if str(item.note) != "":
			notes.append(str(item.note))
	if not added.is_empty():
		var undo := func() -> void:
			for id in added:
				entries.remove_at(index_of(id))
		var why := _commit(undo)
		if why != "":
			errors.append(why)
			added = PackedStringArray()
			notes = PackedStringArray()
	return {added = added, duplicates = duplicates, errors = errors, notes = notes}


## Saves after a change; on failure runs `undo` (restores memory) and returns the reason.
func _commit(undo: Callable) -> String:
	var why := save_file()
	if why != "":
		undo.call()
		changed.emit()
		AppLog.warn("seeds", why)
	return why


# --- Validation ------------------------------------------------------------------------------------

## The entry with every field validated and normalized, or {} when its id or token is unusable.
## Labels are cleaned (TextRules: no control characters, collapsed spaces, at most MAX_LABEL); a
## missing favorite flag is false and a missing time 0; metadata keeps known valid fields only.
static func clean_entry(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var d := raw as Dictionary
	var id: Variant = d.get("id")
	if not id is String or _id_pattern.search(id) == null:
		return {}
	var token: Variant = d.get("token")
	if not token is String or GenDescriptor.token_error(token) != "":
		return {}
	var descriptor := GenDescriptor.from_token(token)
	var label := clean_label(str(d.get("label", ""))) if d.get("label", "") is String else ""
	if label == "":
		label = "Seed " + GenDescriptor.seed_text(descriptor.seed_value)
	var favorite: Variant = d.get("favorite", false)
	var saved: Variant = d.get("saved", 0)
	var saved_ok := (saved is int or saved is float) and is_finite(float(saved)) and float(saved) >= 0.0 and float(saved) < 1e12
	return {
		id = id, label = label, token = descriptor.to_token(), favorite = favorite is bool and bool(favorite),
		saved = int(saved) if saved_ok else 0, meta = clean_meta(d.get("meta", {})),
	}


## Chat rules, except that tabs and line breaks separate words (a label is one line).
static func clean_label(raw: String) -> String:
	return TextRules.sanitize_chat(raw.replace("\t", " ").replace("\n", " ").replace("\r", " "), MAX_LABEL)


static func clean_meta(raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	for key: String in META_FIELDS:  # a constant's order: stable
		var spec: Array = META_FIELDS[key]
		var value: Variant = (raw as Dictionary).get(key)
		match int(spec[0]):
			TYPE_STRING:
				if value is String and (value as String).length() <= int(spec[2]) and TextRules.sanitize_chat(value, int(spec[2])) == value:
					out[key] = value
			TYPE_FLOAT:
				if (value is float or value is int) and is_finite(float(value)) and float(value) >= float(spec[1]) and float(value) <= float(spec[2]):
					out[key] = float(value)
			TYPE_INT:
				if (value is float or value is int) and is_finite(float(value)) and float(value) == floorf(float(value)) \
						and int(value) >= int(spec[1]) and int(value) <= int(spec[2]):
					out[key] = int(value)
	return out


# --- File ------------------------------------------------------------------------------------------

## Reads the library file (see the class description). Replaces the entries in memory.
func load_file() -> void:
	entries.clear()
	loaded = true
	read_only = false
	problem = ""
	skipped = 0
	migrated = false
	kept_copy = ""
	_file_schema = SCHEMA
	if not FileAccess.file_exists(path):
		if not FileAccess.file_exists(_tmp_path()) or DirAccess.rename_absolute(_tmp_path(), path) != OK:
			return
		AppLog.info("seeds", "Recovered the seed library from an interrupted save.")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:  # present but not readable now (locked, no access): never set it aside or overwrite it
		read_only = true
		problem = "The seed library could not be opened (error %d), so it is read-only for now." % FileAccess.get_open_error()
		AppLog.warn("seeds", problem)
		return
	var text: Variant = file.get_as_text() if file.get_length() <= MAX_FILE_BYTES else null
	file.close()
	var json := JSON.new()
	var why := ("it is larger than %d KB" % (MAX_FILE_BYTES >> 10)) if text == null else ""
	if why == "" and json.parse(str(text)) != OK:
		why = "it is not valid JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()]
	if why == "":
		why = _read(json.data)
	if why != "":
		entries.clear()
		skipped = 0
		migrated = false
		read_only = false
		var copy := _keep_copy("unreadable", true)
		if copy == "":
			read_only = true  # it could not be set aside: never overwrite it
			problem = "The seed library could not be read (%s) and could not be set aside, so it is read-only." % why
		else:
			problem = "The seed library could not be read (%s). It was kept as %s and a new library was started." % [why, copy.get_file()]
		AppLog.warn("seeds", problem)
		return
	var notes := PackedStringArray()
	if read_only:
		notes.append(read_only_text())
	if (migrated or skipped > 0) and _keep_copy(("schema%d" % _file_schema) if migrated else "skipped", false) == "":
		read_only = true  # the original could not be copied: never overwrite it
		notes.append("Its original file could not be copied, so the library is read-only.")
	if skipped > 0:
		notes.append("%d seed library entr%s could not be read and %s left out%s." % [skipped, "y" if skipped == 1 else "ies",
			"was" if skipped == 1 else "were", (" (the original file was kept as %s)" % kept_copy.get_file()) if kept_copy != "" else ""])
	problem = " ".join(notes)
	if problem != "":
		AppLog.warn("seeds", problem)
	AppLog.info("seeds", "Seed library: %d entries%s%s%s." % [entries.size(), (" (migrated from schema %d, the original kept as %s)" % [_file_schema,
		kept_copy.get_file()]) if migrated else "", ", read-only" if read_only else "", (", %d skipped" % skipped) if skipped > 0 else ""])


func _read(data: Variant) -> String:
	if not data is Dictionary or (data as Dictionary).get("format") != FORMAT:
		return "it is not a Painting Ball Z seed library"
	var doc := data as Dictionary
	var schema: Variant = doc.get("schema")
	if not (schema is float or schema is int) or not is_finite(float(schema)) or float(schema) != floorf(float(schema)) or float(schema) < 0.0:
		return "its schema is malformed"
	var s := int(schema)
	_file_schema = s
	if s > SCHEMA:
		read_only = true  # a newer layout: read what validates, never write
	while s < SCHEMA:
		if not migrations.has(s):
			return "schema %d has no migration to schema %d" % [s, SCHEMA]
		var next: Variant = (migrations[s] as Callable).call(doc)
		if not next is Dictionary:
			return "the migration from schema %d failed" % s
		doc = next
		s += 1
		migrated = true
	var raw: Variant = doc.get("entries")
	if not raw is Array:
		return "it has no entry list"
	for item: Variant in raw:
		var entry := clean_entry(item)
		if entry.is_empty() or index_of(str(entry.id)) >= 0 or entries.size() >= max_entries:
			skipped += 1
			continue
		entries.append(entry)
	return ""


## Writes the library. "" or why not (read-only, a write error).
func save_file() -> String:
	if read_only:
		return read_only_text()
	var text := JSON.stringify({format = FORMAT, schema = SCHEMA, entries = entries}, "\t", true)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(_tmp_path(), FileAccess.WRITE)
	if file == null:
		return "The seed library could not be saved (error %d)." % FileAccess.get_open_error()
	file.store_string(text)
	var failed := file.get_error()
	file.close()
	if failed != OK:
		return "The seed library could not be saved (error %d)." % failed
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var moved := DirAccess.rename_absolute(_tmp_path(), path)
	if moved != OK:
		return "The seed library could not be saved (error %d)." % moved
	_file_schema = SCHEMA
	return ""


func _tmp_path() -> String:
	return path + ".tmp"


## Keeps the library file under "<name>.<tag>-<unix time>.json" (`move`: instead of it). The path
## kept, or "" when nothing could be kept.
func _keep_copy(tag: String, move: bool) -> String:
	var base := path.get_basename()
	var target := "%s.%s-%d.json" % [base, tag, int(Time.get_unix_time_from_system())]
	var n := 1
	while FileAccess.file_exists(target):
		n += 1
		target = "%s.%s-%d-%d.json" % [base, tag, int(Time.get_unix_time_from_system()), n]
	var result := DirAccess.rename_absolute(path, target) if move else DirAccess.copy_absolute(path, target)
	if result != OK:
		AppLog.warn("seeds", "The seed library file could not be kept as %s (error %d)." % [target.get_file(), result])
		return ""
	kept_copy = target
	return target
