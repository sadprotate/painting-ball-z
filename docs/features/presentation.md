# Presentation (Painting Ball Z)

Actual implementation of Painting Ball Z's look: rendering foundation, biome looks, and (as later tasks add them) character models, environment art, interface, auras, effects, animation, audio presentation and the asset pipeline. Intended presentation: `ART_DIRECTION.md`, `GAME.md` §9 and §15. Every asset's origin is recorded under "Asset provenance".

## Rendering foundation and biome looks (PBZ-083)

**Purpose (ART_DIRECTION.md §3 "one shared rendering foundation" and §6, GEN-06, PROCEDURAL_GENERATION.md §5):** one toon material library, outline approach, sky and sun lighting and colour grading shared by every generated arena, with a visual profile per biome (sunny Earth-like grassland, snow, rocky, alien, cloud). Presentation only: identical on every peer, derived from the arena's biome, never part of the arena signature, nothing networked or recovered (a reconnecting or migrated peer rebuilds it from the arena definition).

**Code:** `game/look/` — `toon.gdshader` (toon material), `outline.gdshader` and `outline_pass.gd` (`OutlinePass`), `sky.gdshader` (stylized sky), `biome_looks.gd` (`BiomeLooks`: profiles, the single source of every look value), `arena_look.gd` (`ArenaLook`: materials, environment, sun, look node). Terrain meshes take the materials through `TerrainBuilder.build(pieces, ArenaLook.materials(biome))` (generation.md "Modular terrain pieces"); arena instantiation (`GeneratedArena`, PBZ-088) adds `ArenaLook.build(biome, extent)` beside the terrain, a development lava look (flat glowing paint-lava surfaces) and refill station pads (cyan ring decals projected on `TerrainBuilder.RENDER_LAYER`, the ground only) until PBZ-139/PBZ-180.

**Toon material (`toon.gdshader`):** a custom `light()` with three light bands (shade below `band_low`, `band_mid` of the light up to `band_high`, full light above; soft edges `band_softness`), shadows receiving only the environment's ambient colour (tinted shadows, never black), no specular, a soft rim (emission). Generated meshes have no UVs, so detail is procedural in world space: top and side colours split by the face normal (`top_threshold`, `top_blend`: grass tops, earth sides), large colour patches (world x/z noise), fine speckle on the face's dominant-axis plane, horizontal strata on sides, running-bond block lines for masonry (`tile_size`, `tile_line`, `tile_strength`), static glints on snow and ice tops (`sparkle`), optional emission (alien accents). Flat face normals (TerrainBuilder) give readable faceted forms.

**Outline (`outline.gdshader`, `OutlinePass`):** a full-screen quad (MeshInstance3D, QuadMesh 2 × 2 drawn at the near plane, never culled, no shadows) in the transparent pass before other transparent effects (render priority −64), reading the depth and normal-roughness buffers (Forward+). Depth edges: Laplacian of view depth relative to the depth (flat slopes give none, independent of distance), neighbours clamped so silhouettes against the sky are drawn on the geometry side; normal creases (high level): largest 1 − n·n′ of the four neighbours. Lines scale with the viewport height (pixels at 1080 lines) and fade out between 150 and 320 m. Level from the graphics setting `graphics/outlines` (settings_ui.md "Graphics"), applied live: off (pass hidden, no cost), low (depth edges, 1 px), high (depth edges and creases, 1.4 px); presets: Low → low, Medium/High/Ultra → high. Colour: the biome's outline colour, a dark tint of its palette.

**Sky (`sky.gdshader`):** horizon gradient (zenith and horizon colours, `horizon_sharpness`) over an abyss colour below the horizon (arenas float over the void), the sun disc and halo from the first directional light, an optional planet (lit day side, terminator, tilted ring hidden behind the disc on its far half; alien), cel-shaded puffy clouds above the horizon (4-octave value-noise fbm, hard coverage edge, two tones from a sample shifted toward the sun) and an optional cloud sea below it (cloud worlds). Static (no time input): no radiance updates.

**Environment (`ArenaLook.environment(biome, extent)`):** sky background (radiance 32, unused), ambient from the profile's colour (the toon shadow tint) and energy, reflections disabled (toon materials have no specular), linear tone mapping (authored colours as designed), colour grading (adjustment saturation and contrast from the profile, brightness 1 multiplied by the Video brightness through `GraphicsSettings.apply_environment`), exponential aerial fog in the horizon colour with density `AERIAL_FOG` / extent (about 15 % at twice the arena extent; the sky unaffected), and the glow and SSAO parameters used when the Bloom and Ambient Occlusion settings switch them on. **Sun (`ArenaLook.sun(biome, extent)`):** directional light with the profile's colour, energy, elevation and azimuth, shadows (4 splits) reaching 1.6 × extent within 60–320 m; shadow quality from the graphics settings. **Look node (`ArenaLook.build`):** `Look` with `Environment` (WorldEnvironment), `Sun` and `Outline`.

**Biome profiles (`BiomeLooks.PROFILES`; material keys `MATERIAL_KEYS` with per-key defaults `MATERIAL_DEFAULTS`):** sunny everywhere; colours original and saturated, environments a step below the team colours and paint; sun about 0.55–0.85 and ambient about 0.8–0.9 so lit surfaces stay just above their albedo and shadows sit near 0.6 of lit (sRGB).

| Biome | Sky | Ground (top / side) | Structures, accent | Outline |
| --- | --- | --- | --- | --- |
| grassland | clear blue, pale horizon, white clouds | grass green / earth brown, strata | cream masonry, terracotta | dark green |
| snow | deep blue, icy horizon | snow white / icy blue rock | slate masonry, red | deep blue |
| rocky | blue over a warm haze | orange sandstone / red-brown, strong strata | sandstone blocks, teal | dark brown |
| alien | violet to pink, ringed teal planet | teal moss / purple rock | pearl masonry, glowing orange | deep violet |
| cloud | bright blue, warm horizon, cloud sea below | cloud white / lavender | gold-trimmed marble, pink | blue-violet |

**Development preview:** `tools/arena_map.gd --look=auto|<biome>` renders a top-down palette preview of generated arenas headless (generation.md "Topologies"): biome top and side colours by face normal, the same three light bands with sun shadows traced on the terrain, ambient tint, outlines at height steps, over the abyss colour. It is a palette and contrast check, not the GPU render.

**Decisions (PBZ-083):**
- Screen-space outlines rather than inverted hulls: the generated meshes are flat-shaded with split normals (hull extrusion would tear at every edge), one pass outlines terrain, players and props alike, and its cost is one quad with a clear off/low/high scale.
- Procedural world-space detail in the toon shader instead of textures: generated geometry has no UVs, the result stays crisp at every size, and no texture assets need provenance or memory.
- Ambient from a colour, reflections disabled and linear tone mapping: the toon look needs authored shadow tints and exact colours, not physically based sky light, and it avoids radiance processing.
- Look values live in `BiomeLooks` (art data in code, like the generator's design constants), not in BalanceConfig: they are not gameplay values.
- Lighting totals were lowered after the preview showed lit surfaces clipping and too-dark shadows; snow structures became slate so they separate from snow ground.

**Tests:** unit `test_arena_look`: the three shaders compile in the headless renderer (its shader compiler reports errors; expected uniforms present), one profile per selection-stage biome, every material key used by 24 generated arenas over all eight families has a style, every biome's materials are cached toon ShaderMaterials for all keys, a generated city builds with toon materials only in every biome (no development material), outline colours darker than every surface of their biome (luminance at most 0.25 and 0.15 below the darkest), suns 35–70° high with shadows over 1.6 × extent, the environment (sky shader with the alien planet, colour ambient, no reflections, linear tone mapping, grading, fog scaled to the extent) and the graphics settings' bloom and brightness on it, the outline pass following `graphics/outlines` live (off hidden, low without creases, high with them) with the biome's colour, every preset choosing a valid level. Settings: `test_graphics_presets`, `test_settings_registry`, `test_settings_window`, `test_settings_migration` PASS with the new setting. Visual: `tools/arena_map.gd --look` previews of every biome (rough mountains, city, temple, islands) reviewed.

**Portal surfaces and views (PBZ-103):** the pockets' linings with live views or group colours, bounded by the Portal Views setting: generation.md "Portal views".

**Outstanding checks:** in-game GPU render of every biome (toon bands, outlines, sky, planet, cloud sea, fog) is NOT RUN: the run avoids windowed Godot runs because they disturbed the owner's use of this PC (headless runs only); due when the arena is instantiated in a match (PBZ-088) and at the environment art pass (PBZ-180). Outline cost per level is measured with the performance tasks (PBZ-158). Subjective look: HUMAN TEST REQUIRED.

## Asset provenance

| Asset | Origin | Licence |
| --- | --- | --- |
| `game/look/*.gdshader`, biome palettes (`BiomeLooks`) | Written for Painting Ball Z during PBZ-083 (no external sources, no textures) | Project-owned |
