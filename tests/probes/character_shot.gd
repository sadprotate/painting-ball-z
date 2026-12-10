## Visual check of the character rig (not headless): captures the local first-person view while
## looking down with another character in front, or (--tp) an external review camera behind the
## local character with its full body shown (art review only: Painting Ball Z has no third-person
## view since PBZ-010).
## Run: godot --path . --resolution 960x540 res://tests/probes/character_shot.tscn -- --profile=dev7 --provider=none --shot=<png> [--tp] [--pitch=-50] [--walk] [--colors=Red,Blue]
extends Node3D

var _args := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		_args[arg.get_slice("=", 0)] = arg.get_slice("=", 1) if arg.contains("=") else "true"
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.3, 0.3)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.5)
	env.environment.ambient_light_energy = 0.5
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, 35, 0)
	add_child(sun)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30, 1, 30)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = box.size
	floor_mesh.mesh = floor_box
	floor_body.add_child(floor_mesh)
	floor_body.position.y = -0.5
	add_child(floor_body)
	var scene := load("res://game/player/player.tscn") as PackedScene
	var other := scene.instantiate() as PlayerCharacter
	other.setup("other", false)
	other.display_order = 3
	add_child(other)
	other.position = Vector3(0.6, 0, -2.6)
	other.rotation.y = deg_to_rad(150)
	var me := scene.instantiate() as PlayerCharacter
	me.setup("me", true)
	me.input.scripted = true
	add_child(me)
	me.pitch = deg_to_rad(float(_args.get("--pitch", "-50")))
	if _args.has("--tp"):
		me.rotation.y = deg_to_rad(-30)
		me.rig.set_view_mode(false)
		var review := Camera3D.new()
		me.add_child(review)
		review.position = Vector3(0.4, 1.9, 2.8)
		review.look_at(me.global_position + Vector3(0, 1.2, 0))
		review.current = true
	if _args.has("--walk"):
		me.input.move = Vector2(0, 1)
	# PBZ-028: --colors=Red,Blue shows the local and the other character in palette colours
	# (team colours in team play), the other's nameplate in its colour.
	if _args.has("--colors"):
		var names := str(_args["--colors"]).split(",")
		var palette := SkinPalette.configured()
		for pair: Array in [[me, names[0]], [other, names[names.size() - 1]]]:
			var index := palette.index_of(str(pair[1]))
			if index >= 0:
				(pair[0] as PlayerCharacter).rig.set_skin_color(palette.color_at(index))
				if (pair[0] as PlayerCharacter).nameplate:
					(pair[0] as PlayerCharacter).nameplate.modulate = Nameplate.text_color(palette.color_at(index))
	for i in 50:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := str(_args.get("--shot", OS.get_user_data_dir().path_join("character.png")))
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit()
