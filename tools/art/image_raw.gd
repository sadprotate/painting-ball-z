extends SceneTree
## PBZ-124 art pipeline helper (presentation.md "Art pipeline"): converts between PNG and raw RGBA8
## so the Python art scripts need no imaging library. Raw files are "<width> <height>\n" followed by
## width * height * 4 bytes.
##   godot --headless --path . -s tools/art/image_raw.gd -- --profile=dev8 --provider=none decode <in.png> <out.rgba>
##   godot --headless --path . -s tools/art/image_raw.gd -- --profile=dev8 --provider=none encode <in.rgba> <out.png>
## (the project's autoloads run: the flags keep this off the network and in a development profile)


func _init() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	var code := 1
	if args.size() == 3 and args[0] == "decode":
		code = _decode(args[1], args[2])
	elif args.size() == 3 and args[0] == "encode":
		code = _encode(args[1], args[2])
	else:
		printerr("usage: decode <in.png> <out.rgba> | encode <in.rgba> <out.png>")
	quit(code)


func _decode(source: String, target: String) -> int:
	var image := Image.load_from_file(source)
	if image == null or image.is_empty():
		printerr("cannot read %s" % source)
		return 1
	image.convert(Image.FORMAT_RGBA8)
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return 1
	file.store_buffer(("%d %d\n" % [image.get_width(), image.get_height()]).to_ascii_buffer())
	file.store_buffer(image.get_data())
	file.close()
	print("decoded %s: %dx%d" % [source, image.get_width(), image.get_height()])
	return 0


func _encode(source: String, target: String) -> int:
	var bytes := FileAccess.get_file_as_bytes(source)
	var newline := bytes.find(10)
	if newline < 0:
		return 1
	var size := bytes.slice(0, newline).get_string_from_ascii().split(" ")
	var width := int(size[0])
	var height := int(size[1])
	var data := bytes.slice(newline + 1)
	if data.size() != width * height * 4:
		printerr("size mismatch in %s" % source)
		return 1
	var image := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, data)
	var error := image.save_png(target)
	print("encoded %s: %dx%d (%s)" % [target, width, height, error_string(error)])
	return 0 if error == OK else 1
