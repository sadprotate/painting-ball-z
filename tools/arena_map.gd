extends SceneTree
## PBZ-079 development tool (generation.md "Topologies"): renders top-down height maps of generated
## arenas into one PNG contact sheet, headless (no window, no GPU): each tile shows the terrain
## height (dark low, bright high), voids in dark blue, the main area (red) and ramp feet (yellow).
## Usage:
##   godot --headless --path . -s res://tools/arena_map.gd -- --provider=none --profile=dev9
##       --out=<png path> [--families=open,irregular,donut] [--seeds=3] [--first-seed=1] [--players=4] [--px=160]
## Families listed are forced one at a time (topology weights); seeds are first-seed, first-seed+1, ….

const BACKGROUND := Color(0.08, 0.1, 0.22)


func _init() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			args[arg.get_slice("=", 0).trim_prefix("--")] = arg.get_slice("=", 1)
	var out := str(args.get("out", "user://arena_map.png"))
	var families := str(args.get("families", "open,irregular,donut")).split(",")
	var seeds := int(args.get("seeds", "3"))
	var first := int(args.get("first-seed", "1"))
	var players := int(args.get("players", "4"))
	var px := int(args.get("px", "160"))
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var sheet := Image.create(px * seeds, px * families.size(), false, Image.FORMAT_RGB8)
	sheet.fill(BACKGROUND)
	for row in families.size():
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		var index := GenTopologyStage.FAMILY_IDS.find(families[row])
		if index < 0:
			push_error("unknown family %s" % families[row])
			continue
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for column in seeds:
			var result := gen.generate(GenDescriptor.create(first + column, players))
			if not result.ok():
				print("%s seed %d: %s" % [families[row], first + column, result.error])
				continue
			_draw(sheet, result.definition, Vector2i(column * px, row * px), px)
			print("%s seed %d: %s" % [families[row], first + column, result.descriptor.describe()])
	cfg.topology_weights = saved
	var error := sheet.save_png(out)
	print("arena map %s (%s)" % [out, error_string(error)])
	quit()


func _draw(sheet: Image, def: Dictionary, origin: Vector2i, px: int) -> void:
	var terrain: Array = def["terrain"]
	var geo := GenGeometry.of(terrain)
	var box := GenGeometry.terrain_aabb(terrain)
	var span := maxf(box.size.x, box.size.z) * 1.05
	var centre := box.get_center()
	var low := box.position.y
	var high := maxf(box.end.y, low + 0.1)
	var to_world := func(x: int, y: int) -> Vector2: return Vector2(centre.x + (x + 0.5 - px * 0.5) / px * span, centre.z + (y + 0.5 - px * 0.5) / px * span)
	for y in px:
		for x in px:
			var w: Vector2 = to_world.call(x, y)
			var hit: Variant = geo.ground_at(w.x, w.y, high + 1.0, low - 1.0)
			if hit == null:
				continue
			var t := clampf(((hit as Vector3).y - low) / (high - low), 0.0, 1.0)
			sheet.set_pixel(origin.x + x, origin.y + y, Color(0.25 + 0.7 * t, 0.35 + 0.6 * t, 0.25 + 0.5 * t))
	var mark := func(p: Vector3, colour: Color, r: int) -> void:
		var cx := int((p.x - centre.x) / span * px + px * 0.5)
		var cy := int((p.z - centre.z) / span * px + px * 0.5)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if cx + dx >= 0 and cx + dx < px and cy + dy >= 0 and cy + dy < px:
					sheet.set_pixel(origin.x + cx + dx, origin.y + cy + dy, colour)
	for p: Vector3 in def["main_area"]["points"]:
		mark.call(p, Color(0.9, 0.15, 0.15), 1)
	for p: Vector3 in def["topology"].get("ramp_feet", []):
		mark.call(p, Color(1.0, 0.85, 0.1), 1)
