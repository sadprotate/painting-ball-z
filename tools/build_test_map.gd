extends SceneTree
## Generates the MFT test map scenes (world/test_map/). Run after changing this file:
##   godot --headless --path . -s res://tools/build_test_map.gd -- --provider=none
## Output: world/test_map/test_map.tscn (root uses MatchWorld), one scene per area under
## world/test_map/areas/, and shared materials under world/test_map/materials/.
## The generated scenes are ordinary editable scenes, but regenerating overwrites them: change
## the map here, not in the editor. Layout: docs/features/testing_diagnostics.md "Test map".

const OUT := "res://world/test_map/"
const CONCRETE := &"concrete"
const METAL := &"metal"
## Doorway height under the header; doors are built to fill it (no see-through slot above a closed
## door, playtest R04).
const DOOR_OPENING := 2.12

var _mats := {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "areas"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "materials"))
	_make_materials()
	var root := Node3D.new()
	root.name = "TestMap"
	root.set_script(load("res://game/match_world.gd"))
	root.set("playable_bounds", AABB(Vector3(-70, -12, -70), Vector3(140, 50, 140)))
	_add(root, _environment())
	_add_area(root, "ground", _ground())
	_add_area(root, "arena", _arena())
	_add_area(root, "interaction", _interaction_area())
	_add_area(root, "lighting", _lighting_area())
	_add_area(root, "movement", _movement_area())
	_add_area(root, "sound", _sound_area())
	_add_area(root, "comms", _comms_area())
	var ball := (load("res://world/test_map/objects/beach_ball.tscn") as PackedScene).instantiate() as Node3D
	ball.name = "BeachBall"
	ball.position = Vector3(0, 0.3, 0)
	root.add_child(ball)
	_spawn_points(root)
	_save(root, OUT + "test_map.tscn")
	print("Test map generated.")
	quit()


# --- Areas ----------------------------------------------------------------------------------

## One concrete ground slab under every area (top at y = 0, x and z -50..50). Walking off any edge
## falls out of bounds; the marked pier east of the movement course is the controlled test spot.
func _ground() -> Node3D:
	var g := Node3D.new()
	_box(g, "Ground", Vector3(100, 1, 100), Vector3(0, -0.5, 0), "concrete", CONCRETE)
	return g


## Central arena (28 x 28 m): metal plate, low walls with an opening to each area.
## North: interaction plaza; west: lighting building; east: movement course; south: sound area.
func _arena() -> Node3D:
	var a := Node3D.new()
	_box(a, "MetalPlate", Vector3(6, 0.04, 6), Vector3(-8, 0.02, 8), "metal", METAL)
	for side in 4:
		var rot := Basis(Vector3.UP, side * PI * 0.5)
		for half in [-1, 1]:
			var center := rot * Vector3(half * 8.0, 0.6, -14.0)
			var size := rot * Vector3(12.0, 1.2, 0.4)
			var wall := _box(a, "Wall%d%s" % [side, "L" if half < 0 else "R"], size.abs(), center, "wall", CONCRETE)
			wall.set_meta(&"acoustic_material", &"low_wall")  # 1.2 m: attenuates, does not block
	_sign(a, "StartSign", Vector3(4.0, 0, -10.5), 0.0, "MFT test map",
			"Technical test map, no objectives.\n\n"
			+ "Move {move_forward} {move_left} {move_back} {move_right}, sprint {sprint}, jump {jump}, crouch {crouch} (hold).\n"
			+ "Use, pick up, read: {interact}. Throw {throw}, drop {drop}. Flashlight {flashlight}. "
			+ "First/third person {toggle_view}. Chat {chat_open}. Push-to-talk {push_to_talk}. "
			+ "Players {player_management}. Diagnostics {toggle_diagnostics}. Menu {pause_menu}.\n\n"
			+ "North: door, lamp switch, north radio. West: lighting building and dark room. "
			+ "East: movement course and the out-of-bounds pier. South: sound rooms, L-shaped corridor and "
			+ "intercom rooms. South-west: recording studio. Far south: south radio and the voice range lane. "
			+ "The beach ball starts at the arena centre; the plate to the south-west is metal.\n"
			+ "The two signs to the west explain voice, chat and player management.")
	var vc := VoiceConfig.load_default()
	_sign(a, "VoiceChatSign", Vector3(-4.0, 0, -10.5), 0.0, "Voice and text chat",
			"Text chat is global: {chat_open} opens it, Enter sends, Escape cancels. Messages fade after a while.\n\n"
			+ "Voice activation is the default: speak and you transmit. Settings > Voice > Transmission switches to "
			+ "push-to-talk (hold {push_to_talk}) or Microphone off; the same page selects the microphone and sets "
			+ "gain and activation threshold, and Microphone test plays your voice back to you only. "
			+ "Settings > Audio > Incoming voice sets how loud others are.\n\n"
			+ "Lobby voice is global. In a match voice is positional: a whisper carries about %d m, normal speech "
			% roundi(vc.whisper_range)
			+ "%d m, a shout %d m (marked on the voice range lane, far south). Walls block voice, closed doors "
			% [roundi(vc.normal_range), roundi(vc.shout_range)]
			+ "muffle it, open doors and corners let it through.")
	_sign(a, "PlayersSign", Vector3(-10.5, 0, -4.0), PI * 0.5, "Players and moderation",
			"{player_management} (or the menu's Players button) opens Player Stats & Management: ping, voice state, "
			+ "your own volume and Mute for each player. It is not a scoreboard.\n\n"
			+ "Vote Kick: any player can start a vote against a player who is not the host. Half of the players "
			+ "connected when it starts must vote Yes (rounded up; ties pass); the starter votes Yes automatically, "
			+ "the target can only vote No. The host can never be vote-kicked.\n\n"
			+ "Host only: Mute for All, Kick (no rejoining this session), Restart Match, Return Everyone to "
			+ "Lobby and End Session.")
	return a


## North plaza: a free-standing wall with a door (usable from both sides), a lamp above the door
## and its switch beside it, and a wall-mounted readable sign.
func _interaction_area() -> Node3D:
	var a := Node3D.new()
	_wall_x(a, "DoorWall", -6.0, 6.0, -24.0, 3.0, "wall", 0.0, 1.0)
	var lamp := _fixture(a, "DoorLamp", Vector3(0, 2.75, -23.55), false, 7.0, 1.2)
	_switch(a, "DoorLampSwitch", Vector3(1.0, 1.3, -23.83), 0.0, [lamp], false)
	_sign(a, "InteractionSign", Vector3(-3.0, 0, -23.825), 0.0, "Interaction",
			"Look at an object: the crosshair ring and prompt show what {interact} does.\n\n"
			+ "Door: {interact} opens it away from you and closes it. It will not close on a player.\n"
			+ "Switch: {interact} toggles the lamp above the door for everyone.\n"
			+ "Beach ball (arena): {interact} picks it up, {throw} throws, {drop} drops. "
			+ "Only one player can hold it; it stays where it is left.\n"
			+ "Signs like this one open only on your screen.", true)
	return a


## West building (roof): hall with two ceiling lamps (north and south half, a switch each beside
## the entrance) and a spotlight + switch on the north wall aimed at a pillar (shadow test); a dark
## room behind a second door (no lamp; flashlight test). Both rooms are InteriorZones with black
## ambient: with the lamps off, the doors closed and no flashlight they are completely dark.
func _lighting_area() -> Node3D:
	var a := Node3D.new()
	var x0 := -36.0
	var x1 := -16.0
	_wall_x(a, "NorthWall", x0, x1, -8.0, 3.0, "wall")
	_wall_x(a, "SouthWall", x0, x1, 8.0, 3.0, "wall")
	_wall_z(a, "WestWall", -8.0, 8.0, x0, 3.0, "wall")
	_wall_z(a, "EntranceWall", -8.0, 8.0, x1, 3.0, "wall", 0.0, 1.2)
	_wall_z(a, "DarkRoomWall", -8.0, 8.0, -30.0, 3.0, "wall", 4.0, 1.0)
	_box(a, "Roof", Vector3(x1 - x0 + 0.3, 0.3, 16.3), Vector3((x0 + x1) * 0.5, 3.15, 0), "dark", CONCRETE)
	var north := _fixture(a, "CeilingLampNorth", Vector3(-23.0, 2.85, -4.0), true, 12.0, 2.0, 0.6)
	var south := _fixture(a, "CeilingLampSouth", Vector3(-23.0, 2.85, 4.0), true, 12.0, 2.0, 0.6)
	_switch(a, "CeilingLampNorthSwitch", Vector3(-16.18, 1.3, 1.4), -PI * 0.5, [north], true)
	_switch(a, "CeilingLampSouthSwitch", Vector3(-16.18, 1.3, 1.9), -PI * 0.5, [south], true)
	var spot := _spot_fixture(a, "Spotlight", Vector3(-26.0, 2.6, -7.6))
	_switch(a, "SpotlightSwitch", Vector3(-24.0, 1.3, -7.83), 0.0, [spot], false)
	_box(a, "ShadowPillar", Vector3(0.5, 2.0, 0.5), Vector3(-26.0, 1.0, -4.0), "trim", CONCRETE)
	# Interior zones: inner wall faces, floor, roof underside, and the room-side face of each door
	# (zone edge on the door's centre plane: x = -16 entrance, x = -30 dark-room door).
	_interior_zone(a, "HallZone", Vector3(-30.0, -0.05, -7.9), Vector3(-16.0, 3.05, 7.9))
	_interior_zone(a, "DarkRoomZone", Vector3(-35.9, -0.05, -7.9), Vector3(-30.0, 3.05, 7.9))
	# Daylight through the entrance (playtest R04): a real light just outside the doorway, aimed in;
	# the closed door blocks it with its shadow, an open door lets it in. Never switched by the door.
	_opening_light(a, "EntranceDaylight", Vector3(x1 + 0.2, 1.6, 0.0), PI * 0.5)
	# Acoustics: hall and dark room are zones; their doors are portals.
	_zone(a, "HallAcoustics", &"hall", Vector3(-30.0, -0.5, -8.0), Vector3(-16.0, 3.3, 8.0))
	_zone(a, "DarkRoomAcoustics", &"dark_room", Vector3(-36.0, -0.5, -8.0), Vector3(-30.0, 3.3, 8.0))
	_portal(a, "EntrancePortal", Vector3(-16.0, 1.2, 0.0), &"hall", &"", "EntranceWallDoor")
	_portal(a, "DarkRoomPortal", Vector3(-30.0, 1.2, 4.0), &"dark_room", &"hall", "DarkRoomWallDoor")
	_sign(a, "LightingSign", Vector3(-17.5, 0, -2.2), PI * 0.5, "Lighting",
			"Two switches beside the entrance control the north and south ceiling lamps; the spotlight switch "
			+ "is on the north wall (it lights the pillar: shadow test). Everyone sees the same light states.\n\n"
			+ "With every lamp off, the doors closed and no flashlight, the hall is completely dark: only real "
			+ "lights illuminate it. Use the flashlight ({flashlight}); other players see your beam. "
			+ "The door at the back leads to a dark room without a lamp; a machine hums in its far corner "
			+ "(heard clearly with that door open, strongly muffled with it closed).")
	# Environmental emitter: a low machine hum in the dark room's far corner (acoustics: the
	# dark-room door muffles it for the hall and the entrance door again for the outside).
	_box(a, "DarkRoomMachine", Vector3(0.8, 0.8, 0.8), Vector3(-35.2, 0.4, -7.2), "metal", METAL)
	_emitter(a, "DarkRoomDrone", Vector3(-35.2, 1.0, -7.2), &"emitter_hum", 0.7, -4.0)
	return a


## East movement course (x 16..30): jump blocks (north), stairs to a platform with a walkable 25°
## slope down, a 55° slope too steep to climb, a crouch tunnel (1.3 m clearance, south), and the
## out-of-bounds pier past the ground's east edge (centre lane z = 0).
func _movement_area() -> Node3D:
	var a := Node3D.new()
	# Jump blocks (z -7..-5): step-up height, jumpable, then two that need the block before.
	var heights := [0.3, 0.6, 1.0, 1.5]
	for i in heights.size():
		var h: float = heights[i]
		_box(a, "JumpBlock%d" % (i + 1), Vector3(2.0, h, 2.0), Vector3(19.0 + i * 3.0, h * 0.5, -6.0), "trim", CONCRETE)
	# Stairs (z -12..-9): 8 steps of 0.25 x 0.4 m to a 2 m platform, walkable slope down the far side.
	for i in 8:
		var top := 0.25 * (i + 1)
		_box(a, "Step%d" % (i + 1), Vector3(0.4, top, 3.0), Vector3(18.2 + i * 0.4, top * 0.5, -10.5), "concrete", CONCRETE)
	_box(a, "StairPlatform", Vector3(4.0, 2.0, 3.0), Vector3(23.2, 1.0, -10.5), "metal", METAL)
	_ramp(a, "WalkableSlope", Vector3(29.489, 0.0, -10.5), PI, 2.0, 25.0, 3.0)
	# Steep slope (z -17..-14): 55°, too steep to walk up, against a 2 m block.
	_box(a, "SteepBlock", Vector3(3.0, 2.0, 3.0), Vector3(27.5, 1.0, -15.5), "concrete", CONCRETE)
	_ramp(a, "SteepSlope", Vector3(24.6, 0.0, -15.5), 0.0, 2.0, 55.0, 3.0)
	# Crouch tunnel (x 20..28, z 5..7 inside): clearance 1.3 m; standing height is 1.8 m.
	for tunnel_part in [_box(a, "TunnelWallN", Vector3(8.0, 1.6, 0.3), Vector3(24.0, 0.8, 4.85), "wall", CONCRETE),
			_box(a, "TunnelWallS", Vector3(8.0, 1.6, 0.3), Vector3(24.0, 0.8, 7.15), "wall", CONCRETE),
			_box(a, "TunnelRoof", Vector3(8.0, 0.3, 2.6), Vector3(24.0, 1.45, 6.0), "dark", CONCRETE)]:
		tunnel_part.set_meta(&"acoustic_material", &"low_wall")
	# Out-of-bounds pier: a metal walkway past the ground's east edge (x = 50) that ends in the void.
	_box(a, "Pier", Vector3(8.0, 0.2, 3.0), Vector3(54.0, -0.1, 0.0), "metal", METAL)
	for i in 6:
		_box(a, "EdgeStripe%d" % (i + 1), Vector3(0.5, 0.03, 0.5), Vector3(57.75, 0.015, -1.25 + i * 0.5),
				"dark" if i % 2 == 0 else "trim", METAL)
	_sign(a, "MovementSign", Vector3(16.5, 0, 2.5), -PI * 0.5, "Movement course",
			"North: blocks of 0.3 m (walk up), 0.6 m (jump {jump}), 1.0 and 1.5 m (jump from the block before).\n"
			+ "Stairs to a platform with a walkable slope down the far side; beyond them a slope too steep to climb.\n"
			+ "South: a low tunnel, hold {crouch} to pass. You cannot stand up under the roof.\n"
			+ "Sprint {sprint} uses stamina; it refills after a short rest.")
	_sign(a, "OutOfBoundsSign", Vector3(46.0, 0, 2.5), -PI * 0.5, "Out-of-bounds test",
			"Walk off the end of the metal pier. Falling out of the map returns you to a spawn point "
			+ "(technical recovery, not a death): position and velocity reset, everyone sees it. "
			+ "A ball thrown out returns to its start.")
	return a


## South sound area: a room with a looping test emitter, a neighbouring room behind a connecting
## door, and an L-shaped corridor with a door at each end (open-top: sunlit, no roof).
## Batch 03 uses these for proximity voice and occlusion tests (walls, corner, closed doors).
func _sound_area() -> Node3D:
	var a := Node3D.new()
	# Emitter room (x -12..-4, z 20..28), door to the north and a connecting door east.
	_wall_x(a, "HumRoomNorth", -12.0, -4.0, 20.0, 3.0, "wall", -8.0, 1.0)
	_wall_x(a, "HumRoomSouth", -12.0, -4.0, 28.0, 3.0, "wall")
	_wall_z(a, "HumRoomWest", 20.0, 28.0, -12.0, 3.0, "wall")
	_wall_z(a, "ConnectingWall", 20.0, 28.0, -4.0, 3.0, "wall", 26.0, 1.0)
	_emitter(a, "TestEmitter", Vector3(-8.0, 1.0, 25.0), &"emitter_hum")
	_box(a, "EmitterBox", Vector3(0.5, 0.8, 0.5), Vector3(-8.0, 0.4, 25.0), "metal", METAL)
	# Quiet room (x -4..4, z 20..28), door to the north (facing the arena's south opening).
	_wall_x(a, "QuietRoomNorth", -4.0, 4.0, 20.0, 3.0, "wall", 0.0, 1.0)
	_wall_x(a, "QuietRoomSouth", -4.0, 4.0, 28.0, 3.0, "wall")
	_wall_z(a, "QuietRoomEast", 20.0, 28.0, 4.0, 3.0, "wall")
	# L-shaped corridor, 2 m wide: south from a door at (9, 18) to the corner at (9, 33), then west
	# to a door at (-6, 33).
	_wall_x(a, "CorridorNorthEnd", 7.7, 10.3, 18.0, 3.0, "wall", 9.0, 1.0)
	_wall_z(a, "CorridorEastOuter", 18.0, 34.3, 10.15, 3.0, "wall")
	_wall_z(a, "CorridorEastInner", 18.0, 31.85, 7.85, 3.0, "wall")
	_wall_x(a, "CorridorSouthInner", -6.0, 8.0, 31.85, 3.0, "wall")
	_wall_x(a, "CorridorSouthOuter", -6.0, 10.3, 34.15, 3.0, "wall")
	_wall_z(a, "CorridorWestEnd", 31.7, 34.3, -6.0, 3.0, "wall", 33.0, 1.0)
	# Acoustics: rooms and the two corridor legs are zones (the rooms are open-top for daylight but
	# are treated as closed rooms); doors and the corridor bend are portals.
	_zone(a, "HumRoomAcoustics", &"hum_room", Vector3(-12.0, -0.5, 20.0), Vector3(-4.0, 3.5, 28.0))
	_zone(a, "QuietRoomAcoustics", &"quiet_room", Vector3(-4.0, -0.5, 20.0), Vector3(4.0, 3.5, 28.0))
	_zone(a, "CorridorNorthAcoustics", &"corridor_north", Vector3(7.85, -0.5, 18.0), Vector3(10.15, 3.5, 31.85))
	_zone(a, "CorridorWestAcoustics", &"corridor_west", Vector3(-6.0, -0.5, 31.85), Vector3(10.15, 3.5, 34.15))
	_portal(a, "HumRoomPortal", Vector3(-8.0, 1.2, 20.0), &"hum_room", &"", "HumRoomNorthDoor")
	_portal(a, "ConnectingPortal", Vector3(-4.0, 1.2, 26.0), &"hum_room", &"quiet_room", "ConnectingWallDoor")
	_portal(a, "QuietRoomPortal", Vector3(0.0, 1.2, 20.0), &"quiet_room", &"", "QuietRoomNorthDoor")
	_portal(a, "CorridorNorthPortal", Vector3(9.0, 1.2, 18.0), &"corridor_north", &"", "CorridorNorthEndDoor")
	_portal(a, "CorridorBendPortal", Vector3(9.0, 1.5, 31.85), &"corridor_north", &"corridor_west")
	_portal(a, "CorridorWestPortal", Vector3(-6.0, 1.2, 33.0), &"corridor_west", &"", "CorridorWestEndDoor")
	_sign(a, "SoundSign", Vector3(3.0, 0, 17.0), PI, "Sound and acoustics",
			"Every positional sound and every voice follows the same rules: solid walls block the direct path, "
			+ "closed doors muffle strongly, open doors, openings and corners let sound through (quieter and duller "
			+ "the more bends it takes). Doors fade smoothly while they swing.\n\n"
			+ "West room: a looping test emitter (Ambience volume). Listen with its doors open and closed, from the "
			+ "room next door and from behind its walls.\n"
			+ "East: an L-shaped corridor with a door at each end. With a partner at the far end, talk around the "
			+ "bend, then close a door.\n"
			+ "Solo: use the recording station (south-west studio). {toggle_diagnostics} shows the acoustics line "
			+ "(your zone, active sources).")
	return a


## Batch 03 communication area: two intercom rooms (south-east), paired radio stations far apart
## (south range and north plaza), and the recording block (south-west): a studio with the
## recording station and a neighbouring room behind a connecting door.
func _comms_area() -> Node3D:
	var a := Node3D.new()
	# Intercom rooms A (x 14..20) and B (x 22..28), z 20..26, doors to the north.
	for room in [["IntercomRoomA", 14.0, 17.0, &"intercom_a"], ["IntercomRoomB", 22.0, 25.0, &"intercom_b"]]:
		var x0: float = room[1]
		var door_x: float = room[2]
		_wall_x(a, room[0] + "North", x0, x0 + 6.0, 20.0, 3.0, "wall", door_x, 1.0)
		_wall_x(a, room[0] + "South", x0, x0 + 6.0, 26.0, 3.0, "wall")
		_wall_z(a, room[0] + "West", 20.0, 26.0, x0, 3.0, "wall")
		_wall_z(a, room[0] + "East", 20.0, 26.0, x0 + 6.0, 3.0, "wall")
		_zone(a, room[0] + "Acoustics", room[3], Vector3(x0, -0.5, 20.0), Vector3(x0 + 6.0, 3.5, 26.0))
		_portal(a, room[0] + "Portal", Vector3(door_x, 1.2, 20.0), room[3], &"", room[0] + "NorthDoor")
		_voice_device(a, room[0] + "Intercom", Vector3(door_x, 1.45, 25.83), PI, &"intercom_demo", &"intercom",
				"Intercom " + ("A" if x0 < 20.0 else "B"), false)
	# Paired radio stations: south (start of the voice range) and north plaza.
	_voice_device(a, "RadioSouth", Vector3(-14.0, 0.0, 40.0), PI, &"radio_demo", &"radio", "Radio (south)", true)
	_voice_device(a, "RadioNorth", Vector3(8.0, 0.0, -20.0), 0.0, &"radio_demo", &"radio", "Radio (north)", true)
	# Recording block: studio (x -24..-16) and neighbour room (x -32..-24), z 22..30.
	_wall_x(a, "StudioNorth", -24.0, -16.0, 22.0, 3.0, "wall", -20.0, 1.0)
	_wall_x(a, "StudioSouth", -32.0, -16.0, 30.0, 3.0, "wall")
	_wall_z(a, "StudioEast", 22.0, 30.0, -16.0, 3.0, "wall")
	_wall_z(a, "StudioConnecting", 22.0, 30.0, -24.0, 3.0, "wall", 26.0, 1.0)
	_wall_x(a, "NeighbourNorth", -32.0, -24.0, 22.0, 3.0, "wall")
	_wall_z(a, "NeighbourWest", 22.0, 30.0, -32.0, 3.0, "wall")
	_zone(a, "StudioAcoustics", &"studio", Vector3(-24.0, -0.5, 22.0), Vector3(-16.0, 3.5, 30.0))
	_zone(a, "NeighbourAcoustics", &"neighbour", Vector3(-32.0, -0.5, 22.0), Vector3(-24.0, 3.5, 30.0))
	_portal(a, "StudioPortal", Vector3(-20.0, 1.2, 22.0), &"studio", &"", "StudioNorthDoor")
	_portal(a, "StudioConnectingPortal", Vector3(-24.0, 1.2, 26.0), &"studio", &"neighbour", "StudioConnectingDoor")
	var station := Node3D.new()
	station.set_script(load("res://game/objects/recorder_station.gd"))
	station.name = "RecorderStation"
	station.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(-20.0, 0.0, 28.6))
	a.add_child(station)
	# Recording test spots (floor markers): near, through the north door, round the corner (no line
	# of sight), behind the south wall, and the neighbour room behind the connecting door.
	for spot: Array in [["1", Vector3(-20.0, 0, 26.0)], ["2", Vector3(-20.0, 0, 17.0)], ["3", Vector3(-26.5, 0, 19.0)],
			["4", Vector3(-20.0, 0, 31.5)], ["5", Vector3(-28.0, 0, 26.0)]]:
		_floor_marker(a, "RecordingSpot" + spot[0], spot[1], Vector3(0.6, 0, 0.6), spot[0])
	_sign(a, "RecordingSign", Vector3(-22.5, 0, 21.825), PI, "Recording station",
			"Solo acoustic test. Inside: {interact} at the station, Record a few seconds (your own microphone only, "
			+ "30 s at most), Stop, tick Loop, Play, close the panel and walk to the numbered floor marks:\n"
			+ "1 near the station: clear.  2 outside, straight through this door: open, then close the door "
			+ "(strongly muffled).  3 round the corner to the west: no line of sight, it bends through the "
			+ "doorway.  4 behind the south wall: blocked, only a faint muffled remainder via the door.  "
			+ "5 next room: through the connecting door, open and closed.\n"
			+ "The recording stays on this computer, is never sent or saved and is cleared when you leave the match.",
			true)
	_sign(a, "IntercomSign", Vector3(21.0, 0, 18.6), PI, "Intercoms",
			"Intercom A and Intercom B hang on the back walls of the two rooms behind this sign. Hold {interact} "
			+ "while aiming at one to talk: the other plays your voice with an intercom sound, positioned in its own "
			+ "room (heard through its door like any sound). Release to stop.\n"
			+ "Light: white = transmitting, gray = receiving. One talker per intercom. Holding works in every "
			+ "transmission mode except Microphone off; a host mute and your own Mute apply here too.")
	_sign(a, "RadioSign", Vector3(-16.2, 0, 40.0), PI, "Radio demonstration",
			"This radio is paired with the one north of the arena (east of the door and lamp switch). Hold {interact} at "
			+ "one to talk: the other plays your voice with a radio sound wherever it stands, at any distance. "
			+ "Release to stop. Nobody needs to carry anything; there are no channels or batteries.")
	_voice_range_lane(a)
	return a


## Voice range lane (Task 36): open ground south of the sound area, a straight 35 m line from the
## start mark beside the south radio, with marks at the default whisper, normal and shout ranges
## (from VoiceConfig at generation time) and at the maximum range. Nothing obstructs it.
func _voice_range_lane(a: Node3D) -> void:
	var vc := VoiceConfig.load_default()
	var start := Vector3(-14.0, 0, 43.0)
	var length := vc.max_range
	var line := MeshInstance3D.new()
	line.name = "VoiceRangeLine"
	var line_mesh := BoxMesh.new()
	line_mesh.size = Vector3(length, 0.01, 0.1)
	line.mesh = line_mesh
	line.material_override = _mats["trim"]
	line.position = start + Vector3(length * 0.5, 0.005, 0)
	a.add_child(line)
	for mark: Array in [["start", 0.0], ["whisper", vc.whisper_range], ["normal", vc.normal_range],
			["shout", vc.shout_range], ["limit", vc.max_range]]:
		var label := "%s %d m" % [mark[0], roundi(mark[1])] if mark[1] > 0.0 else "start"
		_floor_marker(a, "VoiceRange" + str(mark[0]).capitalize(), start + Vector3(mark[1], 0, 0), Vector3(0.15, 0, 2.0), label)
	_sign(a, "VoiceRangeSign", Vector3(-16.5, 0, 43.0), PI * 0.5, "Voice range lane",
			"Two players: one stands at the start mark and talks, the other walks east along the line.\n"
			+ "Speaking intensity sets how far your voice carries: whisper about %d m, normal speech %d m, shouting "
			% [roundi(vc.whisper_range), roundi(vc.normal_range)]
			+ "%d m, never more than %d m. Full volume up to %d m, then it fades to silence at the range. "
			% [roundi(vc.shout_range), roundi(vc.max_range), roundi(vc.full_volume_distance)]
			+ "{toggle_diagnostics} shows your current intensity and range while you talk. In the lobby voice is "
			+ "global, so test this in a match.")


## Wall intercom or radio station (game/objects/voice_device.gd); +Z of the transform faces the user.
func _voice_device(parent: Node, node_name: String, at: Vector3, rotation_y: float, channel: StringName,
		profile_id: StringName, display_name: String, pedestal: bool) -> void:
	var device := Node3D.new()
	device.set_script(load("res://game/objects/voice_device.gd"))
	device.name = node_name
	device.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	device.set("channel", channel)
	device.set("profile_id", profile_id)
	device.set("display_name", display_name)
	device.set("pedestal", pedestal)
	parent.add_child(device)


func _spawn_points(root: Node3D) -> void:
	var holder := Node3D.new()
	holder.name = "SpawnPoints"
	_add(root, holder)
	for i in 8:
		var angle := TAU * i / 8.0
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (i + 1)
		var pos := Vector3(sin(angle), 0.0, cos(angle)) * 5.0 + Vector3(0, 0.05, 0)
		marker.transform = Transform3D(Basis(Vector3.UP, angle), pos)  # facing the centre
		_add(holder, marker)


func _environment() -> Node3D:
	var env_root := Node3D.new()
	env_root.name = "Environment"
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.57, 0.6)
	sky_mat.sky_horizon_color = Color(0.75, 0.75, 0.76)
	sky_mat.ground_horizon_color = Color(0.6, 0.6, 0.6)
	sky_mat.ground_bottom_color = Color(0.3, 0.3, 0.3)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	env_root.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	env_root.add_child(sun)
	return env_root


# --- Helpers --------------------------------------------------------------------------------

## Wall along X at z (x0..x1), 0.3 m thick. door_x (not NAN) cuts a doorway with a Door.
func _wall_x(parent: Node, wall_name: String, x0: float, x1: float, z: float, height: float,
		mat: String, door_x: float = NAN, door_width: float = 1.0) -> void:
	if is_nan(door_x):
		_box(parent, wall_name, Vector3(x1 - x0, height, 0.3), Vector3((x0 + x1) * 0.5, height * 0.5, z), mat, CONCRETE)
		return
	var left := door_x - door_width * 0.5
	var right := door_x + door_width * 0.5
	_box(parent, wall_name + "A", Vector3(left - x0, height, 0.3), Vector3((x0 + left) * 0.5, height * 0.5, z), mat, CONCRETE)
	_box(parent, wall_name + "B", Vector3(x1 - right, height, 0.3), Vector3((right + x1) * 0.5, height * 0.5, z), mat, CONCRETE)
	_box(parent, wall_name + "Header", Vector3(door_width, height - DOOR_OPENING, 0.3), Vector3(door_x, (height + DOOR_OPENING) * 0.5, z), mat, CONCRETE)
	_door(parent, wall_name + "Door", Vector3(door_x, 0, z), 0.0, door_width)


## Wall along Z at x (z0..z1). door_z (not NAN) cuts a doorway with a Door.
func _wall_z(parent: Node, wall_name: String, z0: float, z1: float, x: float, height: float,
		mat: String, door_z: float = NAN, door_width: float = 1.0) -> void:
	if is_nan(door_z):
		_box(parent, wall_name, Vector3(0.3, height, z1 - z0), Vector3(x, height * 0.5, (z0 + z1) * 0.5), mat, CONCRETE)
		return
	var low := door_z - door_width * 0.5
	var high := door_z + door_width * 0.5
	_box(parent, wall_name + "A", Vector3(0.3, height, low - z0), Vector3(x, height * 0.5, (z0 + low) * 0.5), mat, CONCRETE)
	_box(parent, wall_name + "B", Vector3(0.3, height, z1 - high), Vector3(x, height * 0.5, (high + z1) * 0.5), mat, CONCRETE)
	_box(parent, wall_name + "Header", Vector3(0.3, height - DOOR_OPENING, door_width), Vector3(x, (height + DOOR_OPENING) * 0.5, door_z), mat, CONCRETE)
	_door(parent, wall_name + "Door", Vector3(x, 0, door_z), -PI * 0.5, door_width)


## Acoustic zone (audio/acoustics/acoustic_zone.gd) spanning the box from corner a to corner b.
func _zone(parent: Node, node_name: String, zone_id: StringName, a: Vector3, b: Vector3) -> void:
	var zone := Node3D.new()
	zone.set_script(load("res://audio/acoustics/acoustic_zone.gd"))
	zone.name = node_name
	zone.position = (a + b) * 0.5
	zone.set("zone_id", zone_id)
	zone.set("size", (b - a).abs())
	parent.add_child(zone)


## Acoustic portal between two zones ("" = outside), optionally through a door (sibling name).
func _portal(parent: Node, node_name: String, at: Vector3, zone_a: StringName, zone_b: StringName, door_name: String = "") -> void:
	var portal := Node3D.new()
	portal.set_script(load("res://audio/acoustics/acoustic_portal.gd"))
	portal.name = node_name
	portal.position = at
	portal.set("zone_a", zone_a)
	portal.set("zone_b", zone_b)
	if door_name != "":
		portal.set("door", NodePath("../" + door_name))
	parent.add_child(portal)


func _door(parent: Node, door_name: String, at: Vector3, rotation_y: float, width: float) -> void:
	var door := Node3D.new()
	door.set_script(load("res://game/objects/door.gd"))
	door.name = door_name
	door.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	door.set("width", width)
	door.set("height", DOOR_OPENING)
	door.set("material", _mats["metal"])
	parent.add_child(door)


## Ceiling/wall lamp: LightFixture with an OmniLight3D (shadows on) and an emissive "Lamp" mesh.
func _fixture(parent: Node, fixture_name: String, at: Vector3, on: bool, light_range: float, energy: float,
		attenuation := 1.0) -> Node3D:
	var fixture := Node3D.new()
	fixture.set_script(load("res://game/objects/light_fixture.gd"))
	fixture.name = fixture_name
	fixture.position = at
	fixture.set("is_on", on)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3(0, -0.2, 0)
	light.omni_range = light_range
	light.omni_attenuation = attenuation
	light.light_energy = energy
	light.light_color = Color(1.0, 0.97, 0.9)
	light.shadow_enabled = true
	light.shadow_bias = 0.05
	fixture.add_child(light)
	_lamp_mesh(fixture, Vector3(0.35, 0.08, 0.35))
	parent.add_child(fixture)
	return fixture


## Wall spotlight aimed down and forward (+Z of the wall it hangs on), shadows on.
func _spot_fixture(parent: Node, fixture_name: String, at: Vector3) -> Node3D:
	var fixture := Node3D.new()
	fixture.set_script(load("res://game/objects/light_fixture.gd"))
	fixture.name = fixture_name
	fixture.position = at
	fixture.set("is_on", false)
	var light := SpotLight3D.new()
	light.name = "Light"
	light.rotation_degrees = Vector3(-38, 180, 0)
	light.spot_range = 12.0
	light.spot_angle = 28.0
	light.light_energy = 4.0
	light.light_color = Color(1.0, 0.98, 0.94)
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	fixture.add_child(light)
	_lamp_mesh(fixture, Vector3(0.2, 0.2, 0.25))
	parent.add_child(fixture)
	return fixture


func _lamp_mesh(fixture: Node3D, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Lamp"
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.95, 0.92)
	mesh.material_override = mat
	fixture.add_child(mesh)


## Wall switch; +Z of the switch faces out of the wall (rotation_y turns it).
func _switch(parent: Node, switch_name: String, at: Vector3, rotation_y: float, targets: Array, on: bool) -> void:
	var sw := Node3D.new()
	sw.set_script(load("res://game/objects/light_switch.gd"))
	sw.name = switch_name
	sw.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	sw.set("is_on", on)
	parent.add_child(sw)
	var paths: Array[NodePath] = []
	for target: Node in targets:
		paths.append(sw.get_path_to(target))
	sw.set("targets", paths)


## InteriorZone (game/lighting/interior_zone.gd) between two corners: black ambient, no sky.
func _interior_zone(parent: Node, zone_name: String, min_corner: Vector3, max_corner: Vector3) -> void:
	var zone := ReflectionProbe.new()
	zone.set_script(load("res://game/lighting/interior_zone.gd"))
	zone.name = zone_name
	zone.call("fit", min_corner, max_corner)
	parent.add_child(zone)


## OpeningLight (game/lighting/opening_light.gd): outside light entering through an opening. `at`:
## centre of the opening just outside the outer wall face; rotation_y turns local -Z into the room.
func _opening_light(parent: Node, light_name: String, at: Vector3, rotation_y: float) -> void:
	var light := SpotLight3D.new()
	light.set_script(load("res://game/lighting/opening_light.gd"))
	light.name = light_name
	light.transform = Transform3D(Basis(Vector3.UP, rotation_y) * Basis(Vector3.RIGHT, deg_to_rad(-12.0)), at)
	parent.add_child(light)


func _make_materials() -> void:
	_material("concrete", Color(0.55, 0.55, 0.55), 0.0, 0.95)
	_material("wall", Color(0.68, 0.68, 0.68), 0.0, 0.9)
	_material("metal", Color(0.62, 0.63, 0.65), 0.85, 0.35)
	_material("dark", Color(0.3, 0.3, 0.3), 0.0, 0.9)
	_material("trim", Color(0.85, 0.85, 0.85), 0.0, 0.8)


func _material(key: String, color: Color, metallic: float, roughness: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	var path := OUT + "materials/%s.tres" % key
	ResourceSaver.save(mat, path)
	_mats[key] = load(path)


## Static box with collision and a surface tag (meta "surface", see SurfaceLibrary).
func _box(parent: Node, box_name: String, size: Vector3, center: Vector3, mat: String,
		surface: StringName, rotation_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = box_name
	body.transform = Transform3D(Basis(Vector3.UP, rotation_y), center)
	body.set_meta(&"surface", surface)
	# Acoustics (audio.md): walls and roofs block sound by default; floors, blocks, steps, pillars
	# and other props in the open are acoustically transparent (sound goes around them).
	body.set_meta(&"acoustic_material", &"wall" if mat in ["wall", "dark"] else &"none")
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.material_override = _mats[mat]
	body.add_child(mesh)
	parent.add_child(body)
	return body


## Slab ramp rising from its bottom edge centre `start` along yaw (0 = +X) to `rise` metres at
## `angle_deg`; the slab top passes through `start`.
func _ramp(parent: Node, ramp_name: String, start: Vector3, yaw: float, rise: float, angle_deg: float,
		width: float) -> void:
	var angle := deg_to_rad(angle_deg)
	var run := rise / tan(angle)
	var thickness := 0.3
	var length := sqrt(run * run + rise * rise)
	var tilt := Basis(Vector3(0, 0, 1), angle)
	var normal := tilt * Vector3.UP
	var local_center := Vector3(run * 0.5, rise * 0.5, 0) - normal * thickness * 0.5
	var yaw_basis := Basis(Vector3.UP, yaw)
	var body := _box(parent, ramp_name, Vector3(length, thickness, width), Vector3.ZERO, "concrete", CONCRETE)
	body.transform = Transform3D(yaw_basis * tilt, start + yaw_basis * local_center)


## Readable sign (game/objects/readable_sign.gd); +Z of the sign faces the reader.
func _sign(parent: Node, sign_name: String, at: Vector3, rotation_y: float, title: String, text: String,
		wall_mounted := false) -> void:
	var sign_node := Node3D.new()
	sign_node.set_script(load("res://game/objects/readable_sign.gd"))
	sign_node.name = sign_name
	sign_node.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	sign_node.set("title", title)
	sign_node.set("text", text)
	sign_node.set("wall_mounted", wall_mounted)
	parent.add_child(sign_node)


## Looping environmental sound (game/audio/sound_emitter.gd, Ambience profile, acoustics-shaped).
func _emitter(parent: Node, node_name: String, at: Vector3, sound_id: StringName, pitch := 1.0, volume_db := 0.0) -> void:
	var emitter := AudioStreamPlayer3D.new()
	emitter.set_script(load("res://game/audio/sound_emitter.gd"))
	emitter.name = node_name
	emitter.position = at
	emitter.set("sound_id", sound_id)
	emitter.pitch_scale = pitch
	emitter.volume_db = volume_db
	parent.add_child(emitter)


## Floor marking (mesh only: no collision, no acoustics) with a short upright label just above it.
func _floor_marker(parent: Node, node_name: String, at: Vector3, size: Vector3, text: String) -> void:
	var mark := MeshInstance3D.new()
	mark.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, 0.012, size.z)
	mark.mesh = mesh
	mark.material_override = _mats["trim"]
	mark.position = at + Vector3(0, 0.006, 0)
	parent.add_child(mark)
	var label := Label3D.new()
	label.name = "Label"
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.font_size = 40
	label.pixel_size = 0.008
	label.outline_size = 4
	label.modulate = Color(0.85, 0.85, 0.85)
	label.position = Vector3(0, 0.4, 0)
	mark.add_child(label)


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)


## Saves an area as its own scene and instances it under the map root.
func _add_area(root: Node3D, area_name: String, area: Node3D, at: Vector3 = Vector3.ZERO) -> void:
	area.name = area_name.to_pascal_case()
	var path := OUT + "areas/%s.tscn" % area_name
	_save(area, path)
	var instance := (load(path) as PackedScene).instantiate() as Node3D
	instance.position = at
	root.add_child(instance)


func _save(root: Node, path: String) -> void:
	_set_owner(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("Could not save %s (%d)." % [path, err])
	root.free()


func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		if child.scene_file_path == "":
			_set_owner(child, owner)
