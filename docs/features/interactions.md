# Interactions, shared objects and lighting

Host-authoritative world objects (architecture.md decision 2): the host validates every request and owns every state change; clients render what the host decided. Batch 04 (late join, migration) builds on `get_state()` / `apply_state()` of every entity.

## Entities (`WorldSync`, group `net_entity`)
- Every networked world object joins group `net_entity` and has `net_id` (export; "" = node path relative to the map root, identical on every peer), `net_index` (assigned), `get_state() -> Dictionary`, `apply_state(state, event := &"")`.
- `MatchWorld._ready` calls `WorldSync.register_entities(map)`: sorted by `net_id`, index = wire id (duplicates logged as errors).
- `WorldSync.broadcast_entity(entity, event)` (host): reliable `_rpc_entity_state(index, state, event)`; `event` names a one-shot cue (`pickup`, `throw`, `drop`) so each peer plays the sound once. When the match becomes ACTIVE the host broadcasts every entity once.

## Interaction (`game/interaction/player_interactor.gd`, `PlayerInteractor`)
- Local player only, every physics frame: ray from the eye along the aim, length `PlayerConfig.interact_distance` (2.5 m), mask world|prop|interactable, excluding the player and its held prop. The first hit's nearest ancestor in group `interactable` is the target; its `interaction_prompt(player)` feeds `PlayerCharacter.interaction_prompt` → HUD crosshair ring + `[E] <prompt>`.
- `interact` (E): `interact_locally(player)` if the object handles itself (signs, Task 28), else `reach` animation + `WorldSync.request_interact(target, hit_point)`. `throw` (LMB) / `drop` (G) release the held prop (`throw`/`drop` animations).
- Interactable contract (duck-typed): `interaction_prompt(player) -> String` ("" = unusable now), `host_interact(player)` (host, after validation), optional `interact_locally(player) -> bool`, optional `interaction_bounds() -> AABB`.
- Host validation (`WorldSync.check_reach`): identity from the transport peer; finite point; eye→point ≤ interact_distance + 1.0 m (`REACH_TOLERANCE`, the host sees remote players ~100 ms late); point inside the object's collision bounds grown 0.35 m; line of sight (host ray eye→point, world|prop|interactable, ignoring the requester's held prop) not blocked by anything else; then the object's own rule (`interaction_prompt(player) != ""`). Refusals are logged (`[interact] Refused <id> for <name>: <reason>`) and counted (`WorldSync.stats.refused`).

## Props and ownership (`game/objects/net_prop.gd`, `NetProp`)
- Host: dynamic `RigidBody3D`. Clients: frozen kinematic copy interpolated through `SnapshotBuffer` (100 ms, rotation slerp). Layer prop, mask world|prop; players never collide with props (no standing on or getting stuck on them); instead the host pushes a prop away from any player walking into it (`push_strength`).
- Exclusive holder (`holder` = user_id): `host_interact` picks it up only when free; competing requests are resolved in host arrival order (the later one is refused "not available"). While held, the prop is frozen with collisions off on every peer and follows the holder's `get_hold_point(radius)` (eye + `hold_distance` forward, `hold_drop` down, pulled back from walls), computed locally from that player's pose; the holder's rig wraps both hands around it (`hold_point`).
- Release (`WorldSync.request_release` → `_rpc_release`): only the holder; the host accepts the holder's release point if within 1.5 m of its own expected hold point and reachable from the eye (else uses its own), sets velocity = holder velocity + aim × `throw_speed` (9 m/s) or × `drop_speed`, then broadcasts. `release_objects_of(user_id)` drops everything a player holds on leave/disconnect, out-of-bounds recovery and removal.
- Snapshots (host, `game/prop_send_rate` Hz): 37-byte records (`encode_snapshot`: index, host ms, f32 position, i16 quaternion, f16 velocity, sleeping flag, return-home sequence, impact sequence/strength/surface), batched ≤ 28 per packet (1036 bytes < 1170). Moving props every tick; 3 more after falling asleep; a keyframe per second while asleep.
- Impacts (host): velocity change > `min_impact_speed` (0.9 m/s) during contact → impact strength = Δv / 8 (0..1), surface of the collider. The host plays `<sound_prefix>_impact_<surface>` (fallback: the surface's `impact_sound`), volume/pitch scaled by strength, and emits a `GameNoise` event; clients play it when the impact sequence changes, delayed by the interpolation delay so sound and bounce coincide.
- Out of bounds: the host returns the prop to its map placement (technical recovery, logged). There is no manual reset; props stay where players leave them.
- Known limitation: after a throw the holder sees the ball pause for about one round trip plus 100 ms before it flies (no client-side prediction of thrown objects).

## Beach ball (`game/objects/beach_ball.tscn`)
`NetProp` with radius 0.28 m, mass 0.45 kg, bounce 0.62, friction 0.6, linear damp 0.3, angular damp 1.0, continuous collision; grayscale six-gore shader (`beach_ball.gdshader`) so spin is visible. Test map: `BeachBall` at the arena centre. No damage, no score.

## Doors (`game/objects/door.gd`, `Door`, `@tool`)
- Built from exports (`width`, `height`, `thickness`, `material`, `surface` = metal); node at the bottom centre of the doorway, panel along local X, hinge at −X. `open_angle` 100°, `open_time` 0.55 s (smoothstep). The panel is an `AnimatableBody3D` (layer world|interactable) moved directly (an AnimatableBody3D does not sync its physics body when a parent node rotates — found in testing).
- State `{open, swing}` host-authoritative; every peer animates. Opens away from the player who opens it. Never traps: the host refuses to close while a player is inside the closing sweep (box query on the player layer) and reopens if someone steps in while it closes.
- Sounds: `door_open` when it starts opening, `door_close` when it latches. No locks or keys.
- Batch 03 occlusion API: `is_open`, `get_open_amount()` (0..1), `get_obstruction()` (= `obstruction` when closed, 0 once a third open), `panel_body()`, signal `state_changed(open)`.

## Light switches and fixtures
- `LightSwitch` (`game/objects/light_switch.gd`): wall plate (interactable layer only), lever; `targets` = NodePaths to `LightFixture`s or plain `Light3D`s; state `{on}` host-authoritative; `switch_click` sound on every peer.
- `LightFixture` (`game/objects/light_fixture.gd`): toggles every `Light3D` child and the emissive `Lamp` mesh child together (`set_light_on`).
- Test map: plaza door lamp + switch (north); lighting building (west): two ceiling lamps (north/south half, on, omni range 12 m, energy 2.0, attenuation 0.6, shadows) with a switch each beside the entrance, wall spotlight (off) + switch aimed past a pillar, dark room (no lamp) behind a door. Both rooms are `InteriorZone`s; the roof blocks the sun.

## Interior darkness (`game/lighting/interior_zone.gd`, `InteriorZone`, playtest C02)
- A `ReflectionProbe` subclass (`@tool`) for rooms that must be able to go completely dark: `interior` (no sky), ambient mode color with `ambient` (default black), `blend_distance` 0 (hard edge), reflection `intensity` 0, updated once. Inside its box only real `Light3D`s (lamps, spotlights, flashlights) illuminate surfaces, with their shadows; outside it the normal sky ambient applies. Darkness is real lighting, not a UI overlay; the HUD keeps its own contrast (outlined crosshair, light text).
- Placement rule: the box covers the inner wall faces, the floor, the ceiling underside and the room-side face of each closed door (box edge on the door's centre plane), never the outer wall faces. `fit(min_corner, max_corner)` sets it from two corners. Any future map can drop one per room; `ambient` can be raised for rooms that should never be pitch black.
- Why (playtest C02, "room still visible with both lamps off"): the old probes used a 0.09 gray ambient in the hall, blended sky ambient 1 m into the room along every wall and door (default `blend_distance`), and kept reflections captured once while the lamp was on. Emissive lamp meshes already switch off; the sun cannot enter (roof; the east doorway faces away from the sun), so an open entrance door shows the bright outside but adds no bounce light (no global illumination in the template).
- Measured (screenshot probe `--shot-nohud --shot-stats`, hall from inside the entrance, 1152×648): all lamps on 98.5 % of pixels visible (mean luminance 0.49); one ceiling lamp 85.7 % (0.27), pillar and character shadows; all off, doors closed, no flashlight 0.0 % (max 0.0000, completely dark); all off + flashlight 14.5 % (only the beam); dark room 0.0 %.

## Surfaces (`game/surfaces/`, Task 20)
- `SurfaceDefinition` resource: `id`, `display_name`, `footstep_sound`, `landing_sound`, `impact_sound`, `footstep_volume_db`, `noise_multiplier`. Shipped: `concrete.tres`, `metal.tres` (metal +1 dB footsteps, ×1.25 noise).
- `SurfaceLibrary` (`default_surface_library.tres`, project setting `game/surface_library`): list + `fallback` (concrete). `SurfaceLibrary.surface_of(collider)`: meta `surface` on the collider or its nearest tagged ancestor (stops at the map root); unknown/missing → fallback. Wire id = list index (`index_of`/`by_index`, prop impacts).
- **Add a surface:** new `SurfaceDefinition` .tres (id, sounds), add it to the library's list, tag colliders with meta `surface = &"<id>"` (the map generator's `_box(..., surface)` does it), add the sounds to the audio library. Test map: concrete ground and walls, metal plate in the arena, metal doors and switch plates.

## Shadows
Renderer unchanged (Forward+). Shadows on the sun (`directional_shadow_max_distance` 60 m), lamps, spotlight and the local flashlight; remote flashlights without shadows by default (`PlayerConfig.flashlight_shadows_remote`). Quality infrastructure: `GraphicsSettings` (`core/graphics_settings.gd`, applied by `App._ready`): `[graphics] shadow_quality` low/medium/high → directional and positional atlas sizes 1024/2048/4096 and soft-filter quality. Batch 05 adds the menu and the low-spec preset.

## Flashlight
See player.md "Flashlight": `F` toggles a `SpotLight3D` under the head; the flag is part of the player state, so remote players see the light and its direction (head pitch).

## Signs (`game/objects/readable_sign.gd`, `ReadableSign`, `@tool`, Task 28)
- Board on a post (or `wall_mounted`), built at runtime from exports: `title` (shown on the board, `Label3D`), `text` (multiline), `board_size`, `board_height`, `prompt` ("Read sign"). The board also shows "Read: <interact key>". Collision layer world|interactable, group `interactable`, not a network entity.
- `interact_locally()` opens `ReadablePanel` (`ui/readable_panel.gd`) on the reader's screen only: title + full text in the theme panel, Close button; the interact key, Escape or Close closes it; it registers with `App.push_modal_panel()` (cursor released, gameplay input blocked, the world keeps running) and closes itself when the match ends. No host round trip.
- Text placeholders `{action}` (e.g. `{interact}`, `{jump}`) are replaced with the current key label (`ReadableSign.expand_placeholders`, `PlayerInput.action_label`), so instructions follow rebinding. Test map: one sign per area (testing_diagnostics.md "Test map").

## Tests
- Unit: `test_prop_snapshot_codec` (size, exact position, rotation, full packet under the EOS limit, malformed rejected, prompt only when free), `test_door_and_switch_state`, `test_door_never_traps` (close refused with a player in the sweep, closes when clear, reopens when someone steps in), `test_surface_lookup`, `test_graphics_settings`. PASS.
- `bash tests/e2e/run_pair.sh <godot> <dir> host_objects:client_objects --provider=enet`: client walks to the ball and picks it up (ball in hand, hold pose), host's competing request refused, client throws (4/4 impacts heard on the client, impact noise event on the host), ball at rest at the identical position on both (0.0000 m), host opens the door and switches the lamp (client sees both), far door request refused, near request closes the door on both, client flashlight visible on the host, ball dropped when its holder leaves. Batch 02: PASS.
- Visual (screenshot probe `--shot-match` options, see testing_diagnostics.md): third-person hold pose with both hands on the ball; lighting hall with lamp, spotlight and flashlight. One fix from the captures: flashlight moved ahead of the first-person hands (the hand cast a shadow wedge).
- Signs: `input_gate_probe` (prompt in view, interact opens the panel, cursor released and input blocked, interact closes without reopening, Escape closes without opening the escape menu) PASS; map probe (6 signs reachable, placeholders resolved) PASS; capture of the open start sign: layout OK. Sign readability at a distance on the laptop: HUMAN TEST REQUIRED.
- HUMAN TEST REQUIRED: throw feel and the post-throw pause on the thrower's screen, door feel, shadow quality on the laptop, two-PC EOS sync of all objects.

## History
- Batch 02 T07, T13–T19: interaction system, ownership, beach ball, doors, switches/fixtures, shadow settings, flashlight.
- Batch 02 T20: surface definitions/library; T22: object sounds generated.
- Batch 02 T28: readable signs and reading panel; T29: entity states included in `WorldSync.capture_snapshot()` (sessions.md "World snapshot").
