# Presentation (Painting Ball Z)

Actual implementation of Painting Ball Z's look: rendering foundation, biome looks, and (as later tasks add them) character models, environment art, interface, auras, effects, animation, audio presentation and the asset pipeline. Intended presentation: `ART_DIRECTION.md`, `GAME.md` §9 and §15. Every asset's origin is recorded under "Asset provenance".

## Rendering foundation and biome looks (PBZ-083)

**Purpose (ART_DIRECTION.md §3 "one shared rendering foundation" and §6, GEN-06, PROCEDURAL_GENERATION.md §5):** one toon material library, outline approach, sky and sun lighting and colour grading shared by every generated arena, with a visual profile per biome (sunny Earth-like grassland, snow, rocky, alien, cloud). Presentation only: identical on every peer, derived from the arena's biome, never part of the arena signature, nothing networked or recovered (a reconnecting or migrated peer rebuilds it from the arena definition).

**Code:** `game/look/` — `toon.gdshader` (toon material), `outline.gdshader` and `outline_pass.gd` (`OutlinePass`), `sky.gdshader` (stylized sky), `biome_looks.gd` (`BiomeLooks`: profiles, the single source of every look value), `arena_look.gd` (`ArenaLook`: materials, environment, sun, look node). Terrain meshes take the materials through `TerrainBuilder.build(pieces, ArenaLook.materials(biome))` (generation.md "Modular terrain pieces"); arena instantiation (`GeneratedArena`, PBZ-088) adds `ArenaLook.build(biome, extent)` beside the terrain, the lava's look and the refill station pads (since PBZ-180: `FeatureLooks`, `lava.gdshader`, "Environment art" below).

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

## Branding, typography and interface theme (PBZ-124)

**Purpose (ART_DIRECTION.md §7, §8, §15.5; UI-01):** Painting Ball Z's own identity in every menu: the owner's logo, an application icon from the same branding, an original display typeface and one shared anime-arcade theme replacing MFT's grey one.

**Logo:** `ui/branding/pbz_logo.png` (1280 × 698, transparent), a cleaned, resized copy of the owner's `concept_art/Logo.png` made by `tools/art/make_logo.py`; the reference itself stays in `concept_art/` (never imported or exported).
- Background removal: the flat background colour is the median of the border pixels; the background is every background-like pixel connected to the border, so white highlights enclosed by the letters' outline stay; edge pixels get their alpha by unmixing between the background and the nearest solid colour; far glows keep only coloured light (the reference's grey watercolour haze read as smudges over a dark menu); colours un-premultiplied; cropped and area-filtered to 1280 px.
- Used by `product/logo` (`Product.logo()`): the main menu shows it 230 px tall, and the text title only when there is no logo (the logo carries the name); the boot splash (`application/boot_splash/image`) on the navy `boot_splash/bg_color`. Its animation in the menu belongs to PBZ-125/PBZ-126.

**Icon:** drawn as vectors by `tools/art/make_icon.py` and rendered at each size (no downscaled bitmap): a navy badge with a gold rim, PBZ Display's red "Z" with a thick black outline and a light top edge, the logo's gold orbit ring passing behind and in front of it, and from 48 px the logo's red paintball with a yellow star. `ui/branding/pbz_icon.png` (256 px, `application/config/icon`) and `ui/branding/pbz_icon.ico` (256, 128, 64, 48, 32, 16 px PNG images; `application/icon` of the "Windows Desktop" export preset, embedded into `PBZ.exe`). The logo's own "Z" is fused with its neighbouring letters, so it could not be cut out cleanly.

**Display typeface "PBZ Display":** `ui/theme/fonts/pbz_display.ttf` (60 glyphs, 7.9 KB; PBZ-130 added "$" and "·" for money and HUD separators), drawn and written as TrueType by `tools/art/make_font.py` (no font tool, no download, no existing font traced):
- angular, heavy, slanted about 12°; every glyph a union of chamfered bars and thick diagonals on a 700-unit cap height, the signature corner cut top-left and bottom-right (round letters cut all four);
- A–Z, 0–9 and `! ? . , : ; - + = _ / ' " ( ) % # < > *`; lower case maps to the capitals (a display face); other characters (·, ×, —, accented letters) come from the font fallback;
- used for titles, headers, section headings, buttons and tabs; body text, fields and values keep Godot's default font (ART_DIRECTION §15.5).

**Theme:** `ui/theme/pbz_theme.tres`, the project theme (`gui/theme/custom`), built by `tools/art/build_theme.gd` (every value in one script):
| Role | Colour |
| --- | --- |
| Panels (`NAVY`, 96 %), with a `BLUE_EDGE` border and a hard drop shadow | `#141d4a`, `#3a5bd9` |
| Fields, tracks, lists (`NAVY_DEEP`) | `#0a1030` |
| Buttons (`NAVY_LIGHT` with a `GOLD` edge); hover `GOLD` with `INK` text; pressed `ORANGE` | `#23307a`, `#ffc21a`, `#0d0f26`, `#ff5a1f` |
| Focus ring (keyboard and controller), 3 px with a 3 px expansion | `CYAN` `#3fe0ff` |
| Text, dim text, disabled | `#f2f4ff`, `#a3add9`, `#7c84aa` |
- Shapes: chamfered corners (StyleBoxFlat `corner_detail = 1`) top-left and bottom-right like the typeface; buttons slanted (`skew` 0.16; the focus ring shares the slant); panels 22 px chamfers.
- Type variations keep their names and roles: `TitleLabel` (display 56, gold, ink outline and shadow), `HeaderLabel` (display 30, gold), `SectionLabel` (display 22, cyan), `DimLabel` (15), `FeedbackLabel` (16), `HudLabel` (16, outlined). Buttons use the display face at 19; option buttons the body font (values have every symbol). Tabs (settings window) gold when selected.
- Screens still carrying their own colour overrides (33 in `ui/`) are restyled with their screens (PBZ-126 to PBZ-128).

**Removed:** MFT's `icon.svg` and `ui/theme/mft_theme.tres` (template visuals; kept in Git history and `docs/archive/`).

**Pipeline:** `tools/art/image_raw.gd` converts PNG to and from raw RGBA so the Python scripts need no imaging library:
```
godot --headless --path . -s tools/art/image_raw.gd -- --profile=dev8 --provider=none decode <abs path>/concept_art/Logo.png logo_src.rgba
python tools/art/make_logo.py logo_src.rgba logo.rgba 1280        # then encode to ui/branding/pbz_logo.png
python tools/art/make_icon.py <dir>                               # icon_<size>.rgba; encode each to PNG
python tools/art/make_icon.py --ico ui/branding/pbz_icon.ico <png256> <png128> <png64> <png48> <png32> <png16>
python tools/art/make_font.py ui/theme/fonts/pbz_display.ttf [specimen.rgba]
godot --headless --path . --import
godot --headless --path . -s tools/art/build_theme.gd -- --profile=dev8 --provider=none
```

**Tests:**
- Unit `test_pbz_branding`: the display face has every listed character and lower case renders as the capitals; the logo (1280 px) and the icon (256 px) are transparent at the corners and opaque in the middle; the icon file holds six sizes; every branding path (icon, boot splash, logo, theme, export icon) exists and none points into `concept_art/` (which keeps its `.gdignore`); the theme keeps the six type variations, uses the display face for titles and buttons and the default font for fields, and has a 3 px focus ring; WCAG contrast of label, dim label, button, hovered button and field text and selected list items ≥ 4.5:1, of pressed buttons, titles and section headings ≥ 3:1 (large text). PASS. Full unit 181/181, compile 278/278 PASS.
- Windows export with the new icon (`tools/export_windows.ps1`): OK; all six icon images found inside `PBZ.exe`; the pack contains the logo, theme and font, and no `concept_art` path or MFT theme; the exported `PBZ.exe --headless -- --smoke-exit=4` exits 0 without errors. PASS (2026-12-09).
- Review renders (scripted previews, not the engine): the logo over dark and light backgrounds, the font specimen and the icon at 256/48/32/16 px.

**Decisions:** PBZ-124:
- The typeface is a TrueType outline font written by script rather than a bitmap atlas (ART_DIRECTION §15.5 suggested an atlas): it stays crisp at every size and takes Godot's outlines and shadows; it is still original and drawn by script.
- The logo is the owner's own branding cleaned (ART_DIRECTION §8), not redrawn; the icon is redrawn from it.
- The theme is generated by a script so palette and shapes have one source; contrast is checked by the unit test instead of by eye.

**Outstanding checks:** the in-game render of the theme, the logo on the main menu and the boot splash is NOT RUN (headless runs only while the owner uses this PC); due with the screen reskins (PBZ-126 to PBZ-128), which also replace the remaining per-screen colours. Overall look and readability (UI-01): HUMAN TEST REQUIRED.

## Menu screens (PBZ-126)

**Purpose (ART_DIRECTION.md §7–8, UI-01, UI-03):** the main menu, host, join, progress and lobby screens in the Painting Ball Z style, on MFT's functional screens: the same controls, settings sources, signals, focus order and navigation, restyled through the theme and a few shared components.

**Components** (`UIKit`, `ui/widgets/`; colours only from `UIPalette`, `ui/theme/ui_palette.gd`, the palette the theme script also uses):
- `UIKit.title_block(title, subtitle)`: the display-face header over a `PaintStripe`, an optional dim subtitle.
- `PaintStripe` (`ui/widgets/paint_stripe.gd`): a slanted gold brush stroke with a ragged end, a thinner orange stroke under it and two flicked drops; paints itself in from the left in 0.4 s; with `loop` a stroke sweeps across continuously (busy indicator of the progress screen). Polygons only.
- `UIKit.menu_button()` → `MainMenuButton` variation (display face 28, left-aligned, thick gold bar on the leading edge, orange when hovered); `UIKit.accent()` → `AccentButton` (paint-orange with dark text: a screen's primary action); `UIKit.strip_panel()` → `StripPanel` (small dark strip for text laid over the backdrop). (`MenuButton` is a Godot class, so the variation is `MainMenuButton`; the lobby's real `MenuButton`s keep the ordinary button look.)
- `UIKit.swatch(color)`: a 16 px colour chip with a dark border, cached per colour; always beside the colour's or team's name (colour is never the only information).
- `UIKit.reveal(host, controls, step)`: entrance animation, the controls fading in one after another (0.045 s apart, 0.22 s each), on a tween owned by the screen.
- `MenuBackdrop` (`ui/widgets/menu_backdrop.gd`, under every screen outside a match, in `App`'s background when `product/menu_background` is empty): a bright sky gradient darkening toward the bottom (`SKY_TOP` → `SKY_MID` → `SKY_BOTTOM`), seven broad light rays leaning from the top-right drifting left at 14 px/s, four faint paint splashes in the corners (fixed seed). A 4 × 256 gradient texture and about 40 polygons; redrawn only while visible (hidden in a match with the background). The live menu scene (`MenuScene`, PBZ-125) lies over it.

**Screens:**
- Main menu (after `Main Menu.png`): the logo (200 px) and a column of large slanted buttons on the left (Rejoin <lobby> when available, Host Game, Join Game, Settings, Exit Game), the column sliding in from the left (0.45 s, slight overshoot) and its buttons fading in one after another; the player card at the top right (Player: name field with Save and its message, then the online status with Retry); version, network protocol, studio and development profile in a strip at the bottom right. The right side stays open for the backdrop and the PBZ-125 scene. Focus starts on Host Game (Settings while not signed in), as before.
- Host: painted title "Host Game" with the player range, the inherited fields, Create Lobby accented (and focused).
- Join: painted title, the code row with Join by Code accented, "Public lobbies" as a section heading, Join Selected accented.
- Progress (creating, joining, loading, leaving): the title with the busy paint stroke under it; for the match load, every player's row with its loading state (PBZ-138, "Round intro"). The loading screen between rounds is the match HUD's (PBZ-138).
- Lobby: the lobby name as a painted title (cut with "…" when long) with the visibility line as its subtitle, the code field beside it; "Players n/m" as a section heading; roster rows with the player's character colour as a chip before the name, the team's colour as a chip before the team name (team colours on), the colour's chip in the Colour column, and the status word coloured (Ready green, Away amber, beside the word); the team and colour choices (`LobbyGroupsPanel`) carry the same chips; Ready is accented until the player is ready (Unready is an ordinary button), Start Match is accented.
- Every screen: no colours, styles or fonts of its own (checked by the unit test), everything else from the theme.

**Tests:**
- Unit `test_menu_screens`: the new variations (built-in `MenuButton` unstyled), contrast ≥ 4.5:1 of accent text (normal and pressed), main-menu button text and dim text on a strip over the brightest sky; chips cached with a dark border; fixed splashes; the seven screen scripts contain no colour, style or font code; main menu: column at its margin after the slide, every button large and left-aligned and fully faded in with both cards, focus on a usable button, buttons/player card/footer inside the screen and apart at 16:9, 21:9 and 4:3; host: the title stroke painted in, Create Lobby the one accented button and focused; progress: the busy stroke running; lobby (three sample players, team colours on, the local player ready, one away): team colour chips on the player and team cells and in the team choices, "Ready" green and "Away" amber, the accent moved from Unready to Start Match. PASS. Full unit 182/182, compile 281/281.
- `ui_layout_probe` now also runs headless (no window opens; the root viewport takes each size): see the PBZ-127 row of `docs/run/STATUS.md` for the result.
- PBZ-127: unit `test_settings_and_match_menu` (SideTab contrast ≥ 4.5 in every state; settings: painted title, one SideTab per visible category, only the open one pressed, Save Settings accented, rows faded in, switching moves the gold; match menu: painted title saying the match keeps running, Resume accented and focused; no own colours in the three overlay scripts; unsupported options hidden, see settings_ui.md "Settings window") PASS. SES-12: `menu_live_probe` (testing_diagnostics.md).

**Settings window, in-match menu and dialogs (PBZ-127):**
- `UIKit.scrim(parent, strength)`: the dim layer behind every overlay in the palette's ink (`SCRIM_MENU` 0.5 for the in-match menu so the match shows through, `SCRIM_WINDOW` 0.62 for settings and dialogs); the overlays draw no colours themselves.
- Settings: painted "Settings" title; categories as `SideTab` buttons (slanted, navy with a blue edge, blue when hovered, the open category gold with dark text); Save Settings accented; when a category opens its rows fade in one after another (0.015 s apart; a newer category stops the previous fade). Everything else (window size, rows, focus marks, LB/RB, bindings, feedback) is the inherited settings window.
- In-match menu (Escape, the "Pause Menu" binding): painted title "Match Menu" with "The match keeps running while this menu is open."; Resume accented and focused; the rest inherited (Players, Settings, lobby code, Leave Match, Exit Game); fades in.
- Dialogs (`ModalDialog`: confirmations, leave, exit, reset): painted title.

**Scoreboard (PBZ-128):** the Tab panel (administration.md "Scoreboard") on the in-match scrim: painted title ("Scoreboard" in a match, "Players" in the lobby) with the phase line as subtitle; team strips (`StripPanel`) with the team's colour chip; each player row on a `RowPanel` (dark navy, chamfered), the local player's on `RowPanelSelf` (lighter navy, gold edge); character colour chip before each name, team colour chip on the Team menu; statistic values right-aligned under right-aligned headings; "Host controls" as a section heading; fades in like the other overlays.

**Decisions:** PBZ-126:
- Colour chips replace MFT's grayscale rule (archived template history): team colours are part of Painting Ball Z's presentation (GAME.md), always next to the name.
- The 2D backdrop is part of the menu identity now and stays under PBZ-125's live scene (and behind the host, join and lobby screens), so menus never show a flat colour.
- No reduced-motion option exists; the menu motions are short (≤ 0.45 s) one-time entrances and a slow drift, and nothing flashes.

**Shop (PBZ-129):** progression.md "Shop panel". On the window scrim: painted "Shop" title; the wallet and the time left in `MoneyLabel` (display face, gold, outlined); categories as `SideTab`; upgrade rows as `ShopRow` (navy, a thin blue edge; hover lighter with a light-gold edge; the selected row gold-edged; the labels inside keep light text, so every state stays readable); affordable prices in `PriceLabel` (gold), others dim; the preview card on a `StripPanel`; Buy and Ready accented; a purchase pulses the wallet and the row (`UIKit.flash`, the only brightness tint, kept in the kit); the panel fades in like the other overlays. The rows' text never relies on colour alone: unaffordable rows keep their price and the card says how much is missing; "MAX" and "LIMIT" are words.

**Crosshair (PBZ-164, GAME.md §14):** `MatchHud._Crosshair`: a white centre dot and four short gold strokes in a "+" (gap 5 px, length 6 px), each with an ink outline so it reads on bright skies, snow and paint; a cyan ring when an interactable is targeted. The hitmarkers draw an "×" around it (PBZ-131), so the two never look alike. It replaced the inherited template's grey dot.

**Match HUD (PBZ-130, GAME.md §14, UI-04):** `HudStatus` (`ui/hud/hud_status.gd`) inside `MatchHud`: translucent `HudPlate` plates (dark navy at `HUD_PLATE_ALPHA` 0.82, blue edge, chamfered) at the screen's edges, so the centre stays clear for the crosshair, hit feedback and announcements:
- Top centre: the round ("ROUND 3/10", "ENDLESS") over the clock in `HudTimer` (display 32, gold); the scores either side, each team's round points with its colour chip and "YOU" over your own team, in free-for-all yours and the best opponent's; outside combat the phase line (results, shop ready count, cycle end, loading).
- Top right: SCORE with the cycle total under it; the aura line; MONEY in `HudMoney` (display 22, gold) with the paid round's reward ("+$200") while it shows, or "FROZEN" in endless play; the objective lines; the cycle standings at the cycle's end.
- Bottom right: HOPPER and GAS as numbers and bars (`HudBar` gold, `HudBarGas` cyan), the propellant in the caption ("GAS · CO2"; PBZ-136: "GAS · CO2 · REFILLED" with a brightened bar for 1 s after a refill), RELOADING with the seconds left and an orange bar (`HudBarReload`) while a reload runs, and the effective fire rate ("FIRES 5/S · HOPPER-LIMITED" when the hopper holds the marker back).
- Bottom left, under the chat: JUMPS and DODGES as pips (`ChargePips`, `ui/widgets/charge_pips.gd`: a filled disc is a ready charge, a ring a spent one, the next dodge charge fills clockwise with its recovery) with the seconds left.
- Under the crosshair: one warning in `HudWarning` (display 22, orange), the most urgent first: "OUT OF GAS · REFILL AT YOUR SPAWN", "HOPPER EMPTY · R TO RELOAD" (the bound key; "RELOADING" while it runs), "LOW GAS", "LOW PAINT · R TO RELOAD" (20 % or less, `HudStatus.LOW_SHARE`).
- Captions in `HudCaption` (display 13, dim), values in `HudValue` (display 22); all HUD text is outlined. Notices and the vote banner sit under the clock plate (`MatchHud.NOTICE_TOP`). No health or stamina bar. The display face gained "$" and "·" for money and separators.
- Nothing is sent and nothing needs recovery: the plates read replicated and locally predicted state (MatchPhases, ScoreLedger, Auras, Economy, Objectives, CycleResults, Respawns, `Markers.local_now()`, the local player) 20 times a second and hide outside a match; the gear and movement plates hide while the player has no character.

**Tests (PBZ-130):**
- Unit `test_arcade_hud`: warnings by urgency with the bound reload key; pips sized by count, clamped, progress only while a charge is missing; round label; free-for-all (you and the best opponent) and team score entries with chips; clock and score plates inside 1152 × 648 with one score cell per team, gear and charges hidden without a player; hidden outside a match; plate text over a white sky ≥ 4.5:1 (captions, values, money) and ≥ 3:1 (the large warning); no colours of their own in the HUD scripts.
- `hud_live_probe` (solo ENet match, testing_diagnostics.md): 10/10 PASS.
- `ui_layout_probe`: the match HUD with the chat open fits and its plates, the chat and each other never overlap at all 7 window shapes.

**Decisions:** PBZ-130:
- Plates on the edges rather than a full-width bar: the centre (crosshair, hitmarkers, chain counter, PBZ-131's announcements) stays clear and the chat keeps its corner above the movement plate.
- The hopper and gas figures come from the owner's prediction (`Markers.local_now()`), so they count down with each shot without waiting for the host; the host still decides every shot.
- Warnings are words with the reload key, not colour alone (GAME.md §14), one at a time, the most urgent first.
- The clock plate shows every team's round points in team play but only you and the leader (or the runner-up when you lead) in free-for-all, so eight players never crowd the top; the scoreboard has everyone.

**Outstanding checks:** PBZ-130: the HUD as drawn by the GPU over real arenas is NOT RUN (headless only while the owner uses this PC); readability during rapid combat and at a distance from the screen: HUMAN TEST REQUIRED (UI-04).

**Combat feedback (PBZ-131, GAME.md §14, UI-05):** `HitFeedbackView` (`ui/hud/hit_feedback_view.gd`, rules and aggregation in `FeedbackAnnouncer`, combat.md "Feedback stream"):
- Hitmarkers in `UIPalette.HIT_*` (body `#f2f4ff`, headshot `#ffc21a`, elimination `#ff3348`, ring-out `#ff5a1f`, removal `#3fe0ff`), each also a different shape (ticks; long ticks with cardinal marks; a ring; a dashed ring; a square), ink-outlined; every marker punches in 40 % larger for 90 ms; kills and ring-outs throw a burst of eight rays outward as they fade.
- Announcements as a banner in the upper third (175 px above the crosshair): the line in the display face, 46 px, in its kind's colour (`Announce` white for hits, `AnnounceHead` gold, `AnnounceKill` red, `AnnounceRingOut` orange, `AnnounceRemoval` cyan, `AnnounceAura` light gold; ink outline 12 px and a drop shadow), a `PaintStripe` under it that paints in with the kind's colour and accent, and the other player's name under that (`HudValue`). A new line punches in from 135 % (0.18 s, back easing); a repeat ("HEADSHOT x3") pulses from 115 %. A line too wide for the room between the side plates (`SIDE_CLEARANCE` 250 px each side) shrinks, down to 24 px. While the respawn countdown shows the banner waits (the announcer keeps time).
- Points: "+N" in `PointsLabel` (display 26, gold) beside the crosshair, rising 18 px and fading over its 700 ms window.
- Streak counters: the accuracy chain as a `ChainMeter` (`ui/widgets/chain_meter.gd`) under the crosshair, a slanted cell per hit (white) and a diamond per headshot (gold), filled when landed, the newest popping, with "Chain 3/5 · Heads 1/3 · Bob" under it (`HudCaption`); the power streak in the HUD's score plate (`HudStatus`): STREAK with the aura tier (`HudStreak`, light gold), a bar toward the next tier (`HudBarAura`) and "14/22 TO MAJESTIC!" ("120 · TOP TIER" at Super God Man!).
- The chain meter and the ammunition warning hide with the crosshair while a menu, dialog or the chat owns the input (`set_aim_aids`, from `MatchHud`): the open chat covers the centre on 16:9 windows.

**Tests (PBZ-131):**
- Unit `test_arcade_feedback`: every announcement has a kind with a style; a distinct colour per kind and per hit type; points and streak styles exist; the chain meter clamps, sizes for both chains and pops a new cell; the streak view at a middle tier, the top tier and none; in a 1152 × 648 view a double kill shows in `AnnounceKill` with a red stroke, punches in and settles; a 20/s headshot burst keeps one banner ("HEADSHOT x20"), fills the chain meter and adds up to one "+60"; banner and chain apart and inside the view. `test_combat_feedback` (aggregation at a high rate) unchanged and passing.
- `ui_layout_probe` "HUD plates apart": with the chat open the plates, the chat and the longest banner ("TRIPLE KILL + RING OUT + SHUTDOWN + REVENGE" with a long name) are apart and the warning and chain hidden; with it closed the plates, banner, chain and warning are apart; all 7 window shapes.

**Decisions:** PBZ-131:
- Colour per kind follows GAME.md §14's proposal (white body, gold headshot, red elimination) plus orange ring-outs and cyan removals; shapes and words always differ too.
- The power streak's counter lives in the score plate (a bar to the next tier), the accuracy chain's under the crosshair: GAME.md §5 keeps them independent, and only the chain matters while aiming.
- No reduced-motion setting: the punches are 0.18 s scale changes and nothing flashes or shakes the screen.

**Outstanding checks:** PBZ-131: the feedback as drawn by the GPU and its feel under fire (marker punch, bursts, banner timing) NOT RUN headless; readability and feel: HUMAN TEST REQUIRED (UI-05). Final sounds: PBZ-148 ("Impact, elimination and loot effects", audio.md "Impact and feedback sounds"); the announcer's voice: PBZ-149 (audio.md "Announcer").

## Power auras (PBZ-132)

**Purpose (GAME.md §5, ART_DIRECTION.md §10, UI-07; reference `concept_art/Power-up.png`):** the seven aura stages, each more spectacular than the last, on other players' characters, and a subtle first-person version for the local player. Purely cosmetic (match.md "Power aura and bounty": nothing gameplay reads the aura; the unit test scans the sources).

**Stages (`AuraLook.STAGES`, `game/player/aura_look.gd`; colours from the concept sheet):**
| Tier | Look |
| --- | --- |
| Impressive! | light-blue sparkles rising at the feet, a faint glow disc; no flames |
| Fantastic! | cyan flames |
| Majestic! | taller violet flames, one energy swirl |
| Unstoppable! | gold flames pulsing hard, two swirls |
| Super Strong Man! | large gold flames, two swirls, rocks lifted from the ground |
| Super Strong Man 3! | a pink-orange storm with lightning and rocks |
| Super God Man! | the largest flames, cycling through the rainbow, a halo above the head, lightning, rocks, three swirls |
Flame height (share of the character's height), width, sparkle count and glow radius never shrink from one stage to the next.

**World effect (`AuraEffect`, `game/player/aura_effect.gd`, child "Aura" of another player's `PlayerCharacter` through `set_aura`):**
- Flames: a quad through the character's centre turning about its vertical axis to face the camera (`aura_flame.gdshader`): flame tongues rise from the feet, tallest in the middle, flicker and sway, bright at the edges and translucent inside, with streaks running up. The character's visible surface is always nearer than the quad, so the flames burn around and behind the silhouette and never over it: team colours and the outline stay readable. One shared material per tier; a per-character `seed` keeps them out of step.
- A glow disc at the feet and energy swirls round the body (`aura_ring.gdshader`, flat quads, arcs sweeping round).
- Sparkles (GPU particles, a four-pointed star shader `aura_spark.gdshader`) rising from a ring at the feet; rocks (particles of small prisms) lifted slowly around the feet from Super Strong Man!: no arena geometry moves or breaks.
- Lightning (Super Strong Man 3!, Super God Man!): two or three jagged bolts flashing round the body for 0.12 s, built facing the camera.
- Halo (Super God Man!): a bright torus above the head, bobbing and turning.
- A tier increase flares the flames and sends the glow ring out from the feet (0.6 s).
- All additive and unshaded, no shadows, no collision; the character's own materials are never changed.

**First person (`HitFeedbackView`):** the edge bands of PBZ-058 (outer 7 % of the screen) take the stage's colour (the rainbow stage cycles), flare for 0.6 s when the local player reaches a higher tier, and from Fantastic! show a few sparkles rising inside the left and right bands. Nothing is drawn nearer the centre: aiming stays clear. The local character carries no world aura.

**Budgets (`graphics/effects`, settings_ui.md "Graphics"; `GraphicsSettings.EFFECTS`):** Low: 35 % of each stage's sparkles, no rocks, half the lightning, no screen sparkles; Medium: 65 %, half the rocks, 6 screen sparkles; High: all (at most 48 sparkles and 12 rocks per aura). PBZ-134: the same `particles` share scales the movement effects, and `speed_lines` sets the first-person speed lines (8/14/22; "Animation and movement effects"). Read when a tier is set. Eight Super God Man! auras on High: 8 flame quads, 32 ring quads, 384 sparkles, 96 rocks.

**Tests:**
- Unit `test_aura_effects`: eight stages, each more spectacular, features from their tiers; the flame, ring and sparkle shaders compile in the headless renderer (it reports shader errors: a deliberately broken shader was rejected while checking this); an effect per tier builds its stage's parts with the budget, casts no shadow and has no collision; Low has fewer sparkles and no rocks; lightning builds bolts; a rise flares, a lower tier does not; Normal empties it; a remote character shows the effect through `set_aura` with its own materials unchanged and loses it at Normal; the local character has none; first-person sparkles stay inside the side bands, Low has none; edge colours per stage. `test_auras` (cosmetic contract) unchanged and passing.
- E2E `chains` (ENet pair): the host's character on the client shows the host's replicated tier (tier 2 at the end of the run).

**Decisions:** PBZ-132:
- Flames as a camera-facing quad through the body rather than a shell around it: the anime silhouette of the concept sheet, no flames over the character (team colours readable), and one quad per character.
- Rocks are particles near the feet, never arena pieces (ART_DIRECTION.md: "Lifted rocks are particles, never terrain destruction").
- A new Effects graphics setting (Low/Medium/High, part of the presets) rather than tying auras to another option: later effects (decals, PBZ-137) can share it.

**Outstanding checks:** PBZ-132: the auras as drawn by the GPU, their look against the concept sheet and readability of team colours inside them are NOT RUN (headless only while the owner uses this PC); eight Super God Man! auras cost 0.12–0.21 ms of CPU per frame together with full paint (PBZ-159, "Dense effects profile"), their GPU cost NOT RUN; look and first-person comfort: HUMAN TEST REQUIRED (UI-07).

**Decisions:** PBZ-128: one panel stays the scoreboard and the management screen (GAME.md: "Tab becomes the scoreboard plus accessible player/team management"); the statistic columns appear only during a match so the lobby list stays short; the round's values are shown with the cycle's in tooltips because the round decides the map winner, and map wins are always the cycle's.

**Decisions:** PBZ-127: the in-match menu keeps its inherited name in the bindings ("Pause Menu") but its title says "Match Menu" and that the match keeps running, since nothing pauses (SES-12).

**Outstanding checks:** in-game render of the reskinned screens (the backdrop, strokes, chips and animations as drawn by the GPU) is NOT RUN (headless runs only while the owner uses this PC); look, feel and controller use: HUMAN TEST REQUIRED (UI-01, UI-03).

## Character and equipment models (PBZ-133)

**Purpose (GAME.md §13, ART_DIRECTION.md §4-§5, UI-06; references `concept_art/Character Sheet.png`, `concept_art/Paintball Equipement.png`):** the final stickman of the character sheet and a marker whose marker, hopper, tank and barrel tiers are recognizable at a glance, in the team or player colour, on every character and in the first-person view. Presentation only: the hit volumes stay `StickmanHitboxes` (the marker is not a volume), nothing gameplay reads the models.

**Code (`game/player/model/`):**
- `MeshKit` (`mesh_kit.gd`): procedural meshes, built once per shape and cached (every character shares them): `rounded_box` (superellipsoid: rounded boxes to ellipsoids), `lathe` (surfaces of revolution: bottles, barrels, cuffs, soles; smooth or crisp), `shell` (a piece of a spherical shell fitted to the head: goggle frame, lens, strap, lower mask), `prism` (an extruded outline: marker body, grip, trigger guard, rail, fin, emblems), `splat_outline`, `bolt_outline`. Each triangle faces along its vertex normals (Godot's clockwise front faces, checked per triangle), so no builder depends on vertex order.
- `CharacterLook` (`character_look.gd`): the colours (`KEYS`: dark, mask, vent, lens, white, metal, brass, silver, carbon, gold, glow, gauge) and cel materials of `game/look/toon_character.gdshader`: a flat `skin_color` (the uniform `CharacterRig.tint_material` sets), the three light bands and ambient-tinted shadows of the arena toon material, a soft rim, an optional hard highlight (`gloss`: helmet, lens, metal) and glow (light strips). Fixed parts share one material per key; `team()` gives each character its own team material.
- `StickmanModel` (`stickman_model.gd`): the head (team-coloured sphere; dark goggle frame round a recessed glossy blue lens; strap and buckle at the back; dark lower mask with five vents; a white paint splat on each side), gloves (mitten, thumb, cuff) and boots (white sole, rounded foot, cuff), all sized from `StickmanProportions`: mask, frame, vents and buckle stand at most 7 % of the head radius proud of the head volume, gloves stay within their volume, soles on the ground.
- `MarkerModel` (`marker_model.gd`): the marker built from a `Loadout` (`parts_of`), origin at the grip (right hand), barrel along -Z:

| Part | Tiers and look |
| --- | --- |
| Marker (`MARKER_TIERS`, 7) | team-coloured body a little longer per tier; Rapid adds a white side stripe, Sport a top rail, Pro vents, a second stripe and a gold trigger, Elite a metal front shroud, Turbo glowing side strips, Hyper a third stripe and a gold rear fin |
| Barrel (`BARRELS`, 5) | 0.20, 0.27, 0.35, 0.44 and 0.55 m; a team band from Extended, metal porting rings from Long, a muzzle brake from Advanced, a glowing ring on Extreme-range |
| Hopper (`HOPPER_SIZES`, 3 capacities) | 1.0, 1.16 and 1.32 times the size; gravity feed: dark bowl under a team-coloured lid; electric: boxier dark shell, feed motor at the back, glowing front light strip, gold lightning bolts |
| Tank (`TANKS`, 3 capacities) | longer and wider bottle behind the grip with a team band; CO2: silver with a brass valve; compressed air: dark with a metal regulator and a pressure gauge |

**On the character (`ProceduralHumanoidRig`, player.md "Character rig and animation"):** the world-view marker follows the right glove (`MARKER_OFFSET`, inward so both gloves close on it) and the aim pitch, and hides while an object is held. `set_equipment(loadout)` rebuilds it when the build changes (`PlayerCharacter.refresh_build`: spawn and every `Builds.changed`). In first person the player's camera shows a view model instead (`FP_GRIP`, lower right): the same marker with both gloves and forearms reaching off screen on `PlayerCamera.VIEW_MODEL_LAYER`, no shadow, swaying and bobbing with the camera, dropping out of view while an object is held; the world-view arms, gloves and marker move to `SELF_LAYER` like the head (portal views and shadows keep them). Portal cameras leave the view-model layer out. Paintballs start at the drawn muzzle (`muzzle_position()`; combat.md "Visible paintballs").

**Shop (progression.md "Shop panel"):** `MarkerPreview` (`ui/widgets/marker_preview.gd`) renders the marker in its own world (cel lighting, transparent background, slowly turning, updated only while visible) in the player's colour: the marker after the selected equipment purchase, else the current one.

**Tests:**
- Unit `test_character_models`: kit meshes face outward like Godot's own sphere, sized as asked, cached; the character shader compiles headless with its uniforms; fixed materials shared, team materials per character; a remote character's masked head of 16 parts within 7 % of the head radius, gloves within 8 % of their volume, soles on the ground; the player's colour on head, torso, gloves, boots and marker, not on another character; the tier tables match BALANCE.md's tables and all 17 marker, barrel, hopper, tank, feed and propellant variants look different, barrels longer, hoppers and tanks larger, electric feed and compressed air recognizable, no collision; the world-view marker in the right glove, its muzzle ahead at shoulder height and raised with the aim; the first-person view model of the largest equipment on its own layer without shadow, at least 10° from the crosshair, the muzzle lower right ahead; world arms and marker leave the player's camera and come back; a build change rebuilds the held marker. `test_shop_panel`: the card shows the marker after the selected electric hopper or marker purchase in its own world.
- Unchanged and passing: `test_skin_colors`, `test_nameplates`, `test_portal_views`, `test_stickman_hitboxes`, `test_paintball_view`, `test_paintball_results`, `test_projectile_hits`, `test_aura_effects`, `test_auras`; player course probe 108 checks (the visible stickman on its hit volumes standing, aiming and crouched); `shop_ui_probe` 0 failures; `ui_layout_probe` 154 screens with only the 7 known F3 failures (PBZ-152); e2e `chains` ENet pair PASS (remote shots from the drawn muzzle).

**Decisions:** PBZ-133:
- Models built procedurally in the engine (`MeshKit`) rather than modelled in Blender and imported as glTF: the shapes follow `StickmanProportions` (the hit volumes) and the balance tier tables exactly, 17 equipment variants come from one assembly, no import pipeline or binary assets, and the stickman's simple forms suit it (ART_DIRECTION.md §15.1).
- A first-person view model with its own gloves rather than the world arms reaching to camera-space targets: the shoulders sit 0.6 m below the camera and the arms cannot reach a marker at a comfortable view position; the world arms keep the pose others see (hit volumes), visible to portal views and in the shadow.
- The visible paintball starts at the drawn barrel (view model or held marker) instead of fixed offsets, so shots leave the barrel every player sees.

**Outstanding checks:** PBZ-133: the models as drawn by the GPU (proportions against the character sheet, readability of team colours, cel highlights, the view model's size and place on screen, clipping of the barrel into walls at close range, the shop render) are NOT RUN (headless only while the owner uses this PC; `tests/probes/character_shot.tscn` and `screenshot_probe` need a window); look and comfort: HUMAN TEST REQUIRED (UI-06).

## Player outlines and nameplate readability (PBZ-143)

**Purpose (GAME.md §13 "Subtle colored outline/glow improves readability, without mandatory through-wall visibility (proposed default: visible silhouettes only)", ART_DIRECTION.md §4, UI-06):** a far, thin stickman stays readable against any scenery, its team recognizable under an aura, without revealing anyone behind walls.

**Outline (`PlayerOutline`, `game/look/player_outline.gd`; `player_outline.gdshader`):**
- An inverted hull: the shader is the `material_overlay` of every mesh drawn with the character's own cel material (`CharacterLook`, `PlayerOutline.is_character_mesh`): head, mask, torso, limbs, gloves, boots, marker, hopper, tank, barrel, reload pod. Its back faces are pushed outward along the projected normal by `WIDTH_PX` (1.4) interface pixels at the 648-pixel base height (about 2.3 px at 1080p, 3.1 px at 1440p), so the band keeps its on-screen width at any distance: a stickman at 25 m is ringed as clearly as one at 3 m, and its thin limbs read as coloured strokes. The character's front faces hide the rest of the hull.
- Colour: the player's effective colour (`Groups.skin_color`: team colour in team play, own colour in free-for-all) mixed with `LIGHTEN` (35 %) white, like the nameplate's text; a light grey (`NEUTRAL`) for a neutral player. Unshaded: the same band in shadow and in sunlight. The screen-space ink outline (PBZ-083) traces its outer edge, so the silhouette reads ink, glow, body.
- **No wallhack:** the hull is an ordinary opaque, depth-tested and depth-writing surface; walls, floors, cover and other players in front hide it exactly as they hide the body. Nothing is drawn on top of geometry, nothing is shown that the body does not show.
- Where: other players' characters only (`PlayerCharacter.refresh_outline`, from `apply_appearance`: spawn and every `Groups.changed`, so a team switch recolours it at once). Never the local character (first person; its world model is on `SELF_LAYER`), the first-person view model (`ProceduralHumanoidRig._outline_skip`), the aura, the protection shell, paint marks or other effects (their own materials). `CharacterRig.set_outline(color | null)` keeps the colour, so a rebuilt marker (`set_equipment`, a purchase) is outlined at once (`refresh_outline`). Blinking and hiding follow the rig (`rig.visible`).
- Setting: Gameplay > Player Outlines (`gameplay/player_outlines`, On by default; settings_ui.md) removes or restores it on every other player at once. Local presentation only: nothing is replicated, nothing changes hit volumes or scoring.

**Nameplates under the final presentation:** unchanged in behaviour (player.md "Nameplates": all players, hidden behind geometry, 25 m). Verified with the PBZ presentation: the text keeps the player's colour while an aura burns (auras never recolour the character or plate, PBZ-132), the plate draws above every aura, shell and paint effect (render priority 10, outline 9; the effects use 0) and keeps its depth test with occlusion on, and its colour family matches the outline's (same `LIGHTEN`).

**Decisions:** PBZ-143:
- Inverted hull with a screen-constant width rather than a fresnel rim: a rim fades to nothing on thin limbs at distance, where readability matters most; the hull adds one cheap pass on about 60–90 meshes per character, independent of the outline quality setting.
- No through-wall or always-on-top variant, not even for teammates (GAME.md default "visible silhouettes only"; the owner may ask for a teammate-only option later).
- Corners of the crisp meshes (marker body, grip) leave small notches in the band where their split normals diverge; at 2–3 px they are not worth smoothed normals.

**Outstanding checks:** PBZ-143: the band's look on the GPU (width, colour against each biome, under every aura stage, in portals and fog) and its cost with eight players: in-game review and PERF checks pending (HUMAN TEST REQUIRED for readability in real fights).

## Animation and movement effects (PBZ-134)

**Purpose (GAME.md §13 "fast speed lines", ART_DIRECTION.md §4 and §10, UI-06, UI-08):** the stickman moves like an arcade fighter in both views: jumps, dodges, slides, shots, hits and eliminations each read at a glance, with dust, streaks and speed lines, and equipment changes show on the model. Presentation only: nothing here is sent, recovered or read by gameplay; the hit volumes stay `StickmanHitboxes` (the animations are short and small so the drawn body stays near them).

**Animation (`ProceduralHumanoidRig`, player.md "Character rig and animation"):** one-shot actions from `play_action`, each a short envelope over the existing procedural pose, all amounts in the rig's constants:
- `&"jump"` (owner at takeoff, other peers from the replicated jump count): knees tucked `JUMP_TUCK` in the air.
- `&"dodge"` (same sources): the spine leans into the dodge's direction (at most `DODGE_LEAN`), the legs trail and skip.
- Slide (`CharacterRig.sliding`, the replicated slide flag): lower and leaning back (`SLIDE_LEAN`), the right leg reaching ahead along the ground, the left folded under.
- `&"fire"` (Projectiles, every peer: the owner's predicted shot, others' announced shots): both hands kick the marker `FIRE_KICK` toward the body and back within 0.11 s. Only the model moves: the aim never does (no weapon recoil, GAME.md §5).
- `&"hit"` (Projectiles `shot_result`, every peer gets every hit, friendly and own hits included): the body is pushed away from the impact (`HIT_LEAN`) with the arms thrown out; airborne within `FLAIL_SEC` after a hit (a knocked flight) the arms windmill and the legs splay.
- `&"equip"` (`set_equipment` when the marker's parts change, e.g. a shop purchase): the marker is lifted and turned to show it off.
- Landing dip (existing, by landing strength) and the respawn: `CharacterRig.lowered` while respawning; `&"raise"` at the new life (`Respawns.respawned`).

**First person (the view model):** kicks `FP_KICK` toward the camera with each shot, dips with jumps and landings, lags behind a dodge, tilts low in a slide, jolts with a hit, turns toward the camera to show new equipment, stays down while respawning (no blinking marker in the player's face during the countdown) and rises over `RAISE_SEC` at the new life. The camera and aim are untouched.

**Movement effects (`MovementEffects`, `game/player/movement_effects.gd`, a child of every character, every peer):**
- dust ring when jumping off the ground and at landings stronger than 0.15 (larger with the strength); an air ring for jumps in the air; dust at a grounded dodge;
- a dust trail while sliding;
- streaks trailing the body during a dodge and in fast airborne flight (over `FAST_SPEED` 13 m/s: knockback, launch pads), aligned with the motion; not on the local character (its first-person view has the screen speed lines);
- elimination of another player (`Combat.eliminated`; not for the void, where the character fell out of sight, and not for the local player): a burst of paint in the victim's colour and `EliminationPop` (`game/player/elimination_pop.gd`): a copy of the victim's rig with its colour and marker knocked up and back, tumbling with flailing limbs and shrinking away over `LIFE_SEC` 0.9 s, ending in a gold sparkle. It appears where the player died: `PlayerCharacter.death_position()` is where the character stood before a teleport within `DEPARTURE_MEMORY_MS` (the death's teleport may reach a peer before or after the announcement), else where it stands.
- Particles use `motion_fx.gdshader` (cel puffs facing the camera; streaks along their velocity turned to the camera) and the aura sparkle shader. One-shot bursts are world nodes freed after their lifetime and capped at `MAX_BURSTS` 48 alive per peer; amounts follow the Effects level (`particles`).

**Speed lines (`HitFeedbackView`, first person):** while the local player moves faster than `SPEED_LINES_FROM` 13 m/s (full at 26 m/s, smoothed; not while respawning), white lines radiate from inside the screen's edges outward, redrawn 20 times a second; they never enter the ellipse of `SPEED_LINES_CLEAR` 62 % of the half-size around the crosshair. Count: `speed_lines` of the Effects level (Low 8, Medium 14, High 22).

**Tests:**
- Unit `test_movement_animations`: a shot kicks the held marker back 1.5-6 cm and it returns; a dodge to the right leans into it within `DODGE_LEAN` with the head under 0.15 m from its volume and trailing legs; a slide leans back and puts the right foot 0.4 m ahead of the left; a jump tucks the knees; a hit from the front pushes the body back, the arms flail in the knocked flight and stop after it; new equipment is shown off, an unchanged build plays nothing; the first-person view model kicks 1-5 cm, is lower while respawning, rises after the raise and the aim never moves; dust at jumps and hard landings only, slide dust, streaks trailing a fast flight, bursts capped at 48; the elimination pop starts where the player died before its teleport (none for the void), rises, shrinks and frees itself; a hit makes its target flinch through Projectiles, a miss none; speed lines outside the clear ellipse, more with the Effects level, none when slow.
- Unchanged and passing: `test_character_models`, `test_graphics_settings`, `test_graphics_presets`, `test_paintball_view`, `test_projectile_hits`, `test_paintball_results`, `test_portal_paintballs`, `test_respawns`, `test_arcade_feedback`, `test_aura_effects`, `test_combat_feedback`, `test_slide_acceleration`, `test_jump_accounting`, `test_dodge_charges`; compile 294/294; player course probe (`PLAYER_PROBE`) 0 failures.
- E2E ENet pairs PASS: `chains`: on the host the client's character kicks its marker with its shots and flinches at hits, and its elimination pops on the lane where it died, not at its spawn; on the client the host's marker kicks with its shots and its own character flinches at hits. `respawn`: the client's first-person marker stays down while counting down and rises at the new life.

**Decisions:** PBZ-134:
- Procedural animation layered on the existing IK rig instead of keyframed clips: the rig's poses already come from a few inputs; each action is an envelope over them, which keeps hands on the marker and feet on the ground at any build or speed and needs no animation assets.
- Hit reactions come from the presentation `shot_result` every peer receives, not from the host's knockback signal (host-only), so every peer shows them at once without new messages.
- The elimination shows a temporary copy of the victim's rig rather than delaying the real character's teleport: the authoritative death and respawn timing stay unchanged.
- First-person speed lines scale with the Effects level instead of a separate comfort setting: they stay at the screen's edges, never near the crosshair, and are thin and translucent.

**Outstanding checks:** PBZ-134: the animations and effects as drawn by the GPU (readability of the dodge lean and slide at range, dust and streak density, the elimination pop, the view model's motion, speed lines at 60 FPS) are NOT RUN (headless only); feel and comfort: HUMAN TEST REQUIRED (UI-06, UI-08).

## Pod reload (PBZ-135)

**Purpose (GAME.md §7.1, ART_DIRECTION.md §10, UI-08, EQ-04):** the hopper reload is shown as a one-handed pour from a pod: the left hand takes a pod from the left hip, tips it over the hopper and returns to the marker, while the right hand keeps aiming and firing. In first person the pod and hand intentionally cover part of the view next to the crosshair. Presentation only: the reload's timing and accounting stay `Markers` and `MarkerAmmo` (equipment.md "Reload").

**Progress (`PlayerCharacter.reload_progress()`, 0..1 or -1, written to `CharacterRig.reload_progress` every frame):**
- the owner: from its predicted ammunition (`Markers.local_ammo`: the reload's exact end and `Markers.reload_msec` of its build), so a refill that cancels the reload (respawn, new arena, build change) ends it at once;
- other peers: the owner replicates the start as the player-state action `&"reload"` (`PlayerStateCodec.ACTIONS`, byte 36; older builds decode the new id as no action, so the wire stays compatible) from `Markers.local_reload`; each peer times it with the reload duration of the player's replicated build (`Loadout.reload_seconds()`), and a death ends it (`end_reload_view`, from `MovementEffects`).

**Animation (`ProceduralHumanoidRig`):** phases as shares of the reload: the left hand reaches the pod at the left hip by `RELOAD_GRAB` 0.18, lifts it over the hopper by `RELOAD_POUR` 0.36, pours (the pod tipped `POUR_ANGLE` 2.2 rad about the marker's forward axis, its mouth `POUR_GAP` 0.05 m over the lid, `MarkerModel.hopper_top()`) until `RELOAD_BACK` 0.84 and returns to the fore grip; the pod (`MarkerModel.build_pod`: smoky plastic tube, team-coloured cap, paintballs showing) appears at `RELOAD_POD_IN` and is put away at `RELOAD_POD_OUT`; while it pours, `POD_BALLS` 5 paintballs in the team colour fall from its mouth into the hopper. The right hand and the marker do not move, and shots still kick it (PBZ-134). A reload that ends early returns the hand smoothly.

**First person:** the view model rises a little and cants toward the centre (`FP_POUR_SHIFT`, `FP_POUR_CANT`); the left glove leaves the fore grip, goes down out of view (`FP_POUCH`) and comes back with the pod, which pours from up and in from the hopper (`FP_POUR_ABOVE`) with the elbow swung out to the left (`FP_POUR_ELBOW`), so the pod lies across the view just above and right of the crosshair: about 4.5° from it at the nearest, the hand about 3.7°, the marker kept 11° away, the crosshair itself never covered.

**Tests:**
- Unit `test_pod_reload`: the pod hidden at rest; the left hand at the left hip holding it; the pod tipped 0.05 m over the hopper with all 5 paintballs between its mouth and the lid; the right hand keeps the marker and shots still kick it; the pod put away and the hand back on the grip within 1 cm; first person: the pod within 8° of the crosshair while pouring, every part at least 3° from it, the marker at least 8°, the rest pose clear (16°) before and after; progress 0.5 from the owner's ammunition, -1 without one, 0.25 for another player from the action, -1 after its death; `&"reload"` crosses the state codec.
- Unchanged and passing: `test_movement_animations`, `test_character_models`, `test_marker_reload`, `test_player_state_codec`; compile 294/294; player course probe 0 failures.
- E2E `fire` ENet pair PASS: the host draws both of the client's reloads on its character (the pod in its hand) and shows its own pod in first person, alongside the existing reload checks (firing continues during the reload while moving, dodging and jumping; the hopper refilled once per reload).

**Decisions:** PBZ-135:
- The reload is replicated as a player-state action and timed on each peer from the replicated build instead of sending its end: no new message, and the drawn pour is cosmetic (the host's accounting decides when the hopper refills).
- The left hand pours (the right holds and fires), matching "one-handed" and keeping firing visibly possible.
- The first-person obstruction is placed above and right of the crosshair, never on it: the view is partly covered as GAME.md §7.1 asks while aiming stays possible during the reload.

**Outstanding checks:** PBZ-135: the pour as drawn by the GPU (readability, the obstruction's size on screen at the default field of view, pod and paintball look) is NOT RUN (headless only); feel HUMAN TEST REQUIRED (UI-08, EQ-04). The reload sounds (pour and lid snap) are played by `MarkerSounds` (PBZ-146; audio.md "Marker sounds").

## Propellant and refill presentation (PBZ-136)

**Purpose (GAME.md §7 "CO2 vapor", §7.2, ART_DIRECTION.md §10, UI-08, EQ-08):** CO2 shots visibly puff vapour that obscures the shooter's own view, compressed-air shots show only a faint pop of air, and touching the gas refill zone is visible to everyone. Presentation only: the aim, shots, validation and every authoritative value never read it (equipment.md "Propellant", "Gas refill zone").

**Drawn shots (`PlayerCharacter.draw_shot()`, signal `shot_drawn`):** `Projectiles` calls it for the local player's predicted shot and for every other player's announced shot (replaced the PBZ-134 direct `play_action(&"fire")`): the marker kicks; another player's character emits a vapour puff into its own `VaporCloud` (`emit_vapor()`, CO2 only), so its cloud pools like the owner's. The owner's puff is still emitted by its trigger (`_update_trigger`), never twice.

**World view (`MovementEffects`, other players' characters only):**
- `VaporCloud` (GPU particles, `motion_fx` puffs in `VAPOR_COLOR`): placed at the drawn muzzle (`CharacterRig.muzzle_position()`) with its -Z along the aim, emitting while the character's vapour intensity is above 0.01; its amount follows the intensity (`amount_ratio` 0.25 + intensity), so rapid CO2 fire rolls a thicker cloud that swells and rises.
- `AirRings` (compressed air): a faint ring of small puffs around the barrel's mouth for `AIR_RING_SEC` 0.06 s after each drawn shot, nothing else.
- Counts follow the Effects graphics setting like the other movement effects.

**First person (`VaporOverlay`, `ui/hud/vapor_overlay.gd`, replaced the PBZ-036 placeholder `MatchHud._Vapor`):** the local player's own cloud as a cel-shaded screen overlay on the marker's side (lower right): `LOBES` 9 overlapping lobes, each with a darker rim, a shaded underside and a light top, rolling slowly upward. Size and opacity follow `PlayerCharacter.vapor_intensity()` (one puff fades within `co2_puff_seconds`, rapid fire pools up to `co2_cloud_max`), so rapid CO2 fire hides much more of the lower right view (about 7x one puff's coverage at the bound). Each lobe is shrunk so that at least `CLEAR_SHARE` (10 % of the screen height) around the crosshair stays free. Compressed air never draws it.

**Refill zone:**
- `MatchWorld.set_refill_glow(index, strength)` (a no-op hook on other worlds; `GeneratedArena` blends the spawn pad decal from `PAD_COLOUR` to the bright `PAD_GLOW`).
- Every character's `MovementEffects` (`_update_refill`) checks, each frame, whether it stands in its own spawn's refill zone (`MatchWorld.in_refill_zone`, the same test as `Markers.touch_refill`) and pulses its pad (`PAD_PULSE_HZ` 1.5) while it does; leaving, a world change or the character's removal returns the pad to its resting look. Visible to everyone, including the owner looking down.
- Another player entering the zone also gets a frost puff (burst kind `frost`, once per entry).
- The owner's HUD (`HudStatus`, `Markers.local_gas_refill`) flashes the gas row for `REFILL_FLASH_SEC` 1.0 s after each refill: the caption reads "GAS · CO2 · REFILLED" (`HudStatus.gas_caption`) and the bar's theme colour brightens (`REFILL_BRIGHTNESS` 1.8, no hue of its own).
- The refill sound (a pressurized hiss and a two-note chime, the owner only) is played by `MarkerSounds` (PBZ-146; audio.md "Marker sounds").

**Tests:**
- Unit `test_vapor_and_refill`: another player's CO2 shot emits at the muzzle along the aim (intensity 0.30), compressed air pops a ring that ends and no vapour; the first-person cloud is empty without vapour, grows about 7x from one puff to the bound, stays on the marker's side and 116 px clear of the crosshair (1080 p, every intensity and time sampled); the spawn pad glows while the world's character stands in its zone with one frost puff and returns exactly to `PAD_COLOUR` after; the HUD's gas row flashes for 1.0 s.
- Compile 295/295.
- E2E `fire` ENet pair PASS: in the `electric` phase (CO2) the host draws the client's shots with vapour and no rings, in the `air` phase with rings and no vapour; the host's own character has no world cloud (first person only); at the gas zone the host sees the client's character standing in its own zone (the test that drives the glow). This pair's graybox world has no pads and runs without the UI, so its step checks the glow and the HUD flash only when they exist; both are covered by the unit test.

**Decisions:** PBZ-136:
- The first-person vapour stays a screen-space overlay rather than particles in front of the camera: it is cheap, its coverage is exact and testable, and it is guaranteed to keep the crosshair free (GAME.md: obscures the view, no accuracy change).
- Other players' vapour is derived on each peer from the shots it draws; nothing new is replicated.
- The pad glow is driven by each character's own position test on every peer, so it needs no message; the owner's refill feedback stays on the HUD, where it can't hide the view.

**Outstanding checks:** PBZ-136: the GPU look of the cloud, rings, frost and pad glow, and the overlay's readability in play, are NOT RUN (headless only); feel HUMAN TEST REQUIRED (UI-08, EQ-08).

## Paint trails and splats (PBZ-137)

**Purpose (GAME.md §4.1 "visible projectiles", §13.1, GEN-16, PERF-03):** paintballs leave a readable streak in flight, colourful splats on the scenery where they land and small splats on the characters they hit; everything fades within about 60 s from bounded pools. Presentation only: projectile results, scoring and collision never read it, and evicting a splat changes nothing in play.

**Trails (`PaintballView`, child `Trails`):** a second MultiMesh beside the balls (one instance per ball, `MAX_BALLS`), each a quad from where the ball was `TRAIL_MS` 40 ms earlier on its current leg to the ball (`trail`, `trail_transform`), at most `MAX_TRAIL_M` 1.6 m. The tail never reaches behind the leg's start, so a trail never crosses a portal or starts behind the muzzle. `paint_trail.gdshader` (unshaded) turns each quad about its axis to face the camera, tapers it toward the tail and fades it there and at its sides, in the ball's colour at `TRAIL_ALPHA` 0.8. Cost: one extra draw for every ball in flight.

**Scenery splats (`PaintMarks`, `game/combat/paint_marks.gd`):**
- A fixed pool of splat quads in one MultiMesh under the match world, made with the paintball view (`Projectiles.view()`, `Projectiles.marks()`).
- The pool size is the decal budget of the current `graphics/effects` level (`BalanceConfig.decal_budgets` low/medium/high, 256/512/1024 today; validated: three budgets of 1 to 4096). When it is full the oldest splat is replaced (ring order).
- A splat stays fully visible for `decal_hold_seconds` (30), fades out (updated every 0.1 s) until `decal_fade_end_seconds` (60) and then its slot is hidden.
- Each splat lies on the surface (`LIFT` 8 mm above it, a fraction more for each newer one so overlapping splats don't fight for depth), facing out along the surface normal, 0.34 to 0.52 m across. Its turn, size and shape come from a hash of the shot's key, so every peer draws the same splat.
- `paint_splat.gdshader`: an irregular blob with rounded spikes and up to four droplets, a darker rim and a wet highlight; toon lighting; no depth writes.
- Where splats come from: `PaintballView.landed` (a drawn ball ending on world geometry, with the hit's normal and body), or a host result of kind world that ends a ball still drawn here (`Projectiles._splat_at`: a short ray through the host's contact point finds the surface).
- Only static scenery takes paint (`PaintMarks.paintable`): not moving platforms and other animated bodies (`AnimatableBody3D`), not collapsing tiles (meta `collapse_tile`), not bodies with meta `no_paint`. A splat there would float when the body moves.
- `Projectiles._reset` clears the pool with every new arena (`MatchArena.arena_replaced`), a host change and the end of the match. The pool is freed with the world.

**Character splats (`CharacterPaint`, `game/combat/character_paint.gd`, a child of the hit character made on first use):**
- A host hit result (`Projectiles._on_shot_result`) leaves a 0.12 to 0.18 m splat in the shooter's colour on the hit character's rig mesh nearest the contact point (`nearest_part`: visible meshes, never the first-person view model). It faces out from that part and follows it as the rig animates.
- It copies the part's render layers, so the owner's own hidden body keeps its splats out of the first-person view.
- At most `MAX_SPLATS` 6 per character, the oldest going first. They fade on the same hold and end times and are all removed when the character is eliminated or respawns.
- Batch 01 crash stabilization: the registry also retires a splat synchronously when its owning mesh leaves the tree. Shop equipment rebuilds can destroy painted marker parts independently of the character; their splats must not remain in the fade list. Unchanged body paint stays. The focused `tests/probes/crash_stability_probe.tscn` covers rebuilds, auras, shields, scene replacement and menu paint with actual D3D12 rendering (results and native-crash limitations: `docs/run/CRASH_STABILITY.md`).
- Same shader, with the colour and shape seed as instance uniforms (`tint`, `seed`).

**Tests:**
- Unit `test_paint_trails_and_splats`:
  - trails: 0.3 m 10 ms after the muzzle, 1.2 m at 30 m/s along the flight, capped at 1.6 m at 60 m/s;
  - pool: budgets 256/512/1024 by effects level; 300 splats keep the 256 newest, the oldest slot replaced; a splat lies 8 mm above its surface facing out; full at 15 s, half faded midway through the fade, gone after 60 s; the same transform for the same shot in two pools; out-of-range budgets refused;
  - surfaces: static bodies only (moving bodies, collapse tiles and characters refused);
  - in a generated arena, a ball dropped onto the ground through `Projectiles` leaves one splat on it with the ground's normal, and a reset clears it;
  - characters: a head hit lands on the head part with its layers; 6 splats at most; another player's elimination keeps them, the character's own removes them all.
- Compile 297/297.
- E2E `fire` ENet pair PASS: after all fire phases, the 1232 host results on the scenery left 1232 splats on the host, 512 drawn at the end (the medium budget, the oldest replaced); the longest frame while firing was 12 ms.

**Implementation notes:**
- The dummy renderer used by headless runs cannot read MultiMesh instance data back, so `PaintMarks` and `PaintballView` keep the drawn transforms and colours on the CPU (`splat`, `drawn_transform`, `trail_transform`). Tests read those.
- PBZ-158 measured the pools under eight-player maximum fire (combat.md "Maximum fire-rate load"). On every peer, 1108–1164 balls on the scenery in two bursts of 9.5 s left 512 drawn (the medium budget, oldest replaced). At most 6 splats stayed on a character, and all faded to zero 62 s after the last ball. The drawn-balls step took 0.6–0.8 ms per physics step with up to 186 balls (headless CPU time).

**Decisions:** PBZ-137:
- Splats are MultiMesh quads with a procedural shader instead of `Decal` nodes. A full high budget (1024) would exceed the clustered renderer's element limit and cost per-pixel cluster work. One pooled draw per frame bounds the cost at the price of splats not wrapping around edges.
- Splats skip moving and collapsing bodies rather than following them.
- The splat shape is seeded by the shot, so peers match.
- Character splats are a small per-character set parented to body meshes and cleared at elimination: "preferably characters where feasible" without an unbounded cost.

**Outstanding checks:** PBZ-137: the GPU look of trails and splats (readability, shader compilation on the GPU, sorting against other transparent effects), and the GPU frame time with full pools under eight-player maximum fire, are NOT RUN here (headless only; the CPU side measured by PBZ-158, combat.md "Maximum fire-rate load", and PBZ-159, "Dense effects profile"). Look HUMAN TEST REQUIRED (GEN-16, PERF-03).

## Controller navigation and prompts on the screens (PBZ-142)

**Purpose (UI-02, UI-03, MOV-14; GAME.md §6, §14):** every Painting Ball Z screen works with a controller as well as with keyboard and mouse, and names the right buttons. Behaviour and code: controls.md "Painting Ball Z menus"; scaling decision: settings_ui.md "UI scaling".

What the player sees:
- a dim right-aligned line, only while a controller is the active device, naming the menu's buttons ("LB/RB: pages · A: select · B: back") in the settings window (beside the title), the seed library and the endless configuration (in their footers); the shop's hint names LB/RB for its categories;
- prompts that switch with the device: the Match Menu's Players button, the close line of signs and recorders, the cycle-results status, the chat placeholder's cancel key;
- the seed library's Import page has Paste from Clipboard next to Add to Library (a controller cannot type) on its own row under the player count; the text box takes focus by click only.

**Decisions:** PBZ-142: focus containment in `App` rather than explicit neighbours on every panel (one rule, new panels covered automatically); no interface-scale setting (settings_ui.md); no on-screen keyboard (inherited decision, controls.md "Text chat").

**Outstanding checks:** PBZ-142: real controller navigation of the shop, results, seed library and endless configuration, prompt switching while a menu is open: HUMAN TEST REQUIRED.

## Seed library and endless configuration screens (PBZ-141)

**Purpose (GAME.md §3 "Endless", §9.4, §17; PROCEDURAL_GENERATION.md §12; GEN-03, SES-09, SES-10, UI-11; ART_DIRECTION.md §7):**
- the player's saved arenas, to keep, share and reuse;
- the host's map rotation in the lobby;
- the host's choice of the endless arena's seed;
- copying and saving the arena being played: after the round, from the in-game menu and from the endless configuration (the overview has had it since PBZ-138).

Interface only, over existing systems:
- the library (`SeedLibrary`, generation.md "Seed library") is local and never replicated;
- the rotation is the host's match option (`MatchSetup.host_set_options`, validated like the lobby's other options; generation.md "Rotations");
- the endless arena goes through `MatchPhases.host_endless` and `host_endless_arena` (match.md "Endless regeneration").

Nothing new is sent or recovered.

**Arena seed strip (`ArenaSeedStrip`, `ui/widgets/arena_seed_strip.gd`):**
- One line, "RUBBLE RIDGES · SEED A0V9-B49H-JX35A", with Copy Seed and Save Seed.
- Hidden when no generated arena is loaded; it follows a new arena.
- Copy Seed puts the arena's token on the clipboard, and nothing else (`SeedLibrary.copy_text`).
- Save Seed adds the arena to this profile's library under its name, with its facts.
- Each answer is a `feedback` signal; with `inline`, the line itself shows it for 4 s ("Saved to your seed library as “Rubble Ridges”.", "Already saved as “…”.").

**Seed library screen (`SeedLibraryPanel`, `ui/seed_library_panel.gd`):**
- Where it opens (`App.open_seed_library`):
  - Seed Library in the main menu;
  - the lobby's match options row, for everyone;
  - the in-game menu.

  One at a time; the in-game menu closes first.
- In a match, the arena seed strip.
- The saved arenas: favorites first, then the newest ("★ Sky bridge · 0000-0000-00JHT"). An empty library says how to fill it. A read-only or recovered library shows the library's notice.
- **Arena page** (the selected entry):
  - the name, with Rename;
  - the seed;
  - the facts: "Saved arena · Cloud · City blocks · 67 m · Normal gravity · 8 spawns", or "Seed (arena not built yet)" for a request;
  - "Generator version 1 (this version) · made for 4 players · saved 2026-12-09";
  - how it reproduces, judged for the roster in a session and on version, settings and spawns outside one: "Reproduces exactly for the 3 players here." in green; otherwise the "new generation from the same seed, not a reproduction" text in amber, never claimed as a reproduction;
  - Favorite, Copy Seed, and Delete (confirmed: it cannot be undone).
- **Import page:**
  - pasted tokens, one per line with an optional name;
  - or one typed seed (code, number or phrase), generated for the chosen player count. The count defaults to the roster in a session, otherwise 8 (`DEFAULT_PLAYERS`), so a seed saved from the main menu fits every lobby;
  - the result reports what was added, the duplicates (by name), the errors by line and the "not a reproduction" note of a typed seed.
- **Rotation page** (the host, in the lobby only):
  - the match's rotation: Add Selected Arena, Add Random Map, Move Up, Move Down, Remove, Clear; at most 10 maps;
  - every change applies at once through MatchSetup, and the lobby's line follows ("Mixed rotation (1 saved, 1 random)");
  - random maps stay in the list even before a saved arena makes the rotation custom (a note says the match plays random seeds until then);
  - a map not in this library (after a host change) reads "Saved arena … (not in your library)";
  - a warning for each map that would not reproduce exactly for the roster ("Map 3, “Old map”: made by another generator version: …");
  - a client or a locked lobby is refused by MatchSetup, and the page follows the host role.
- Copy All exports the library as text (one "token name" line per entry).
- Controls: LB/RB switch pages; Escape/B or Back closes. A new session state closes it, because the lobby or match it served has ended.
- The cursor is free while it is open (`App.push_modal_panel`); the match never pauses.

**Endless configuration (`EndlessConfigPanel`, `ui/hud/endless_config_panel.gd`):**
- Who and when (`wanted`): the host only, at the current cycle's results ("Endless Arena") or while the endless arena is played ("New Endless Arena").
- How it opens (`App.open_endless_config`): the final results' Endless Arena, or the player panel's Endless Arena and New Endless Arena. These buttons used to confirm a random seed directly.
- It states the rules: no timer; upgrades and money frozen; the finalized results kept; it lasts until the host returns everyone to the lobby.
- During endless play, the arena seed strip.
- The source (LB/RB switch it):
  - **Random Seed** (the default): "A random seed for the 3 players here.";
  - **From Seed Library**: the list with each entry's facts and how it reproduces for the roster;
  - **Enter a Seed**: a token (that exact arena) or a typed seed (this version's settings for the roster). Errors are shown, and Start stays disabled until the entry is valid.
- One summary line says what will load.
- **Start Endless Arena** (`host_endless`) or **Load New Arena** (`host_endless_arena`). A refusal shows in the status line.
- The panel closes when the phase or the host role no longer allows the choice. Cancel and Escape return to the final results or to play.
- A saved or typed arena follows the saved-arena rules on the host (match.md "Endless regeneration"): a new generation from the same seed is announced to everyone as not a reproduction.

**Round results:** since PBZ-141 they carry the arena seed strip (inline answers) and free the cursor. Movement and fire are locked in this phase anyway, and Tab opens the scoreboard over them. This changes PBZ-140's "no buttons" decision so that seeds can be saved after the round (GAME.md §9.4).

**Tests:**
- Unit `test_seed_screens`:
  - the list puts favorites first; details and reproduction texts for a saved arena, another version and a request; no Rotation page outside the lobby;
  - rename (cleaned), favorite, copy and delete are saved at once, and a re-read file agrees;
  - import: a new token and a duplicate reported; a typed seed for 8 players outside a session; an invalid token refused;
  - the host's rotation: a random map kept, then a mixed rotation, reordered, an older version warned, a stranger's arena named, a client refused, removed, cleared;
  - LB/RB wrap and B closes;
  - the endless configuration: random by default, a saved arena with its reproduction text, empty, invalid, phrase and token entries, refused for a client;
  - Start loads the saved arena's exact request; during endless play Load New Arena loads the typed seed; each closes.
- Probe `intro_live_probe` (real App, solo ENet match), 19/19 PASS:
  - round 1's results save the arena's seed into a probe library, with the cursor free;
  - the seed library opens over the final results with the arena being played;
  - the final results' Endless Arena opens the configuration on top (random by default), and Cancel returns without starting anything.
- `ui_layout_probe`: inside the window at all seven window shapes:
  - the library with 40 forty-character names;
  - the import page with errors;
  - the rotation page with 10 warned maps;
  - the endless configuration's three pages.
- Other runs PASS: menu_live, hud_live and shop_ui probes; unit menu_screens, settings_and_match_menu, results_screens, seed_library, seed_operations, match_rotation, endless, endless_arena, match_options_wire.

**Decisions:** PBZ-141:
- **One library screen for every context.** The rotation editor is a page of the library screen rather than a separate screen: building a rotation needs the library's list anyway, and the page appears only where it applies (the host, in the lobby).
- **Endless configuration as its own small panel.** It has a different purpose (one choice and one action), is host-only and phase-bound, and reuses the library's texts (`SeedLibraryPanel.entry_text`, `facts_text`, `origin_text`, `compat_info`).
- **Rotation edits apply at once.** This matches the lobby's other options: the host never has to remember an Apply button. The editor keeps random maps the options would normalize away, so a mixed rotation can be built in any order.
- **A typed seed outside a session is generated for 8 players.** The library has no roster to go by, and 8 never needs a new generation for a smaller lobby. In a session it is the roster.

**Outstanding checks:** PBZ-141:
- NOT RUN headless: the clipboard (headless has none) and the screens as drawn by the GPU.
- HUMAN TEST REQUIRED: copy, paste and import between two PCs over real EOS; a rotation and an endless arena chosen from the screens with real players (TESTING.md stage 2); controller use of the screens.

## Results screens and final awards (PBZ-140)

**Purpose (GAME.md §3 steps 7-10, §15 "Post-round screen" and "Final scoreboard", §17 "Final awards", SES-03, SES-07, UI-11):** after every map, who won it, how everyone did, what each player earned and what comes next. After the cycle's last map, the final scoreboard with the awards and the host's choice.

Presentation only, over replicated state (ScoreLedger, Economy, CycleResults, MatchPhases, Groups): nothing new is networked or recovered, so a host change shows the same screens. The rules are match.md "Round settlement and ties", "Cycle results", "Continuation" and "Endless arena".

**Round results (`RoundResultsPanel`, `ui/hud/round_results_panel.gd`):**
- When it shows: during the results phase, once the host's settlement has arrived (`ScoreLedger.is_frozen`); never in endless play. It closes with the phase. PBZ-141: the arena's seed with Copy Seed and Save Seed, the cursor free (see "Seed library and endless configuration screens").
- Banner: the round ("ROUND 3/10 · RESULTS") and the outcome in large letters: "BLUE TEAM WINS THE MAP" (in the team's colour), "ANN WINS THE MAP" (gold) or "DRAW".
- Team play: one line with every team's round points, best first, the winner in gold. A single line keeps the screen within 648 px of height with four teams.
- Every player's row (`ResultsKit` table): placement (equal round points share it), colour chip, name, round points, kills, headshots, ring-outs, objective removals and the round's reward (`Economy.reward`, "…" until the payment arrives). Winners are in gold.
- This player's line: "Your reward $122: participation $120 · winner $0 · fighter $2 · loot collected $30".
- What follows: "SHOP OPENS IN 6", or "FINAL RESULTS IN 6" after the cycle's last map.

**Final results (`FinalResultsPanel`, `ui/hud/final_results_panel.gd`):**
- When it shows: during the cycle results of the current cycle (`CycleResults.is_current`).
- Banner: "CYCLE 1 COMPLETE" and the result ("ANN WINS THE CYCLE ON POINTS (4 MAP WINS, 300 POINTS)"; most map wins, then cumulative points, an exact tie shared).
- A scrolling body sized to the window, so eight players, four teams, every award and the session totals always fit:
  - team standings in team play (map wins, points);
  - every player's placement (shared on an exact tie), map wins, points, kills, headshots and ring-outs, the winners in gold;
  - after more than one cycle, "SESSION · 2 CYCLES" with each team's and player's cycles won, map wins and points, kept apart from the cycle;
  - the awards as cards: the award, the winners, what it is for and the value.
- The host's choice:
  - **Next Cycle** (`MatchPhases.host_continue`; a controller starts on it);
  - **Endless Arena** (`host_endless`, confirmed);
  - **Back to Lobby** (`Admin.return_to_lobby`, confirmed);
  - the answer shows under the buttons ("Starting the next cycle.", or the refusal).

  The other players read "The host chooses what follows: another cycle, the endless arena or the lobby." The buttons follow the host role, so after a host change the new host has them. The host validates the choice itself, as from the player panel, whose buttons remain.
- Input: the panel frees the cursor while open (`App.push_modal_panel`, released when it closes); Tab opens the scoreboard over it; Escape opens the menu.
- `CycleResults.hud_text()` keeps the same results in words (F3, the e2e duels).

**Final awards (`FinalAwards`, `game/match/final_awards.gd`):** recognition only, never a victory rule; no achievements framework and nothing kept after the session.
- The awards, in display order:

  | Award | Goes to | Statistic |
  | --- | --- | --- |
  | Top Eliminator | most eliminations | `KILLS` |
  | Sharpshooter | most headshots | `HEADSHOTS` |
  | Ring-Out Master | most ring-outs | `RING_OUTS` |
  | Zone Breaker | most objective removals | `REMOVALS` |
  | Zone Holder | most objective points | `OBJECTIVE` |
  | Unstoppable | longest elimination streak | `BEST_STREAK` |
  | Power Peak | highest aura reached, shown by name | `BEST_AURA` |
  | Treasure Hunter | most loot collected, in money | `LOOT` |
- Rules: each award goes to every player with the highest value (ties shared, names sorted by id); none is given when the highest value is 0; departed players keep theirs ("Departed player").
- Authority: computed from the finalized cycle record (`CycleResults.rows`). That record holds the host's authoritative cycle statistics, frozen at the last settlement, replicated to every peer and recovered after a host change. Because the computation is a pure function of it, every client and a new host show exactly the same awards without anything new on the wire.
- Loot statistic (`ScoreLedger.Stat.LOOT`, new): the money value of the loot a player collected itself, before any shared-income split. The host notes it at each accepted claim (`Economy.host_claim_loot` → `ScoreLedger.host_note_loot`), once per item and only in live play; it is refused after the round's settlement. It is a ledger statistic like the others (round and cycle values), so it replicates, recovers and enters the cycle record with them.

**Tests:**
- Unit `test_results_screens`:
  - the loot statistic counts in live play and is refused after the settlement;
  - a 50-50-20 round reads "DRAW" with places 1, 1 and 3, this player's reward and loot line and "SHOP OPENS IN 6";
  - a decided round names its winner in gold and leads to "FINAL RESULTS IN 8" after the cycle's last map; the panel closes with the phase;
  - six awards from a finalized cycle, with ties shared (eliminations, ring-outs, aura), none for 0 (removals, objective points), the right values and texts ("12 eliminations", "1 headshot", "$1,240", "6 in a row", the aura's name);
  - identical awards on a client and on a new host restored from the record; a departed player keeps its award;
  - the final results: standings, six awards, the host's buttons, no session totals after one cycle;
  - after a second cycle a client sees the session totals and waits, its choice refused; the host's Next Cycle opens the shop and the panel closes.
- `test_wallet_accounting`: each accepted claim counts once for its collector.
- Probe `intro_live_probe` (real App, solo ENet match of two maps), 15/15 PASS:
  - round 1's results show after the real settlement ("RED TEAM WINS THE MAP", "SHOP OPENS IN 2") and close with their phase;
  - after round 2 the final results show with the host's buttons, Next Cycle focused and the cursor free;
  - pressing Next Cycle opens the continuation shop and closes them.
- `ui_layout_probe`: both screens at their fullest, in free-for-all and in team play with four teams (eight long names, every award with one shared by all eight, the session totals), inside the window at all seven window shapes.
- ENet duels `phases` and `loot_rounds_gen` PASS with the larger ledger rows.
- Sizes: eight players with 32-character ids and ten teams encode the ledger to 1088 bytes (was 1056) and the cycle results to 1004 bytes (was 988), both inside one EOS packet (unit tests).

**Decisions:** PBZ-140:
- Awards are derived on every peer from the replicated finalized record instead of being sent: the same authority (the host's statistics), no new message, and nothing that could disagree after a host change.
- "Most treasure collected" needed a per-player loot figure, so it became a ledger statistic rather than a separate counter: it then shares the ledger's exactly-once rules, freeze, replication, recovery and cycle reset. It costs 2 to 3 bytes per player in the ledger's message. That message now has 18 bytes to spare at the worst case, so later per-player figures belong in their own section.
- The round results had no buttons and kept the cursor captured (the shop follows within seconds); PBZ-141 added Copy Seed and Save Seed and frees the cursor (GAME.md §9.4). The final results free the cursor for the host's choice and for scrolling.

**Outstanding checks:** PBZ-140:
- NOT RUN headless: the screens as drawn by the GPU.
- HUMAN TEST REQUIRED: readability of the results after a real round and of the final results after a real ten-map cycle (SES-07, UI-11, TESTING.md stage 2), and the host's choice over real EOS.

## Respawn and protection cues (PBZ-139)

**Purpose (GAME.md §11, SES-04, SES-05):** a player who dies sees its fixed spawn with its own character blinking there and a clear three-second countdown, then knows at a glance that it is protected, for how long, and that firing ends it. Other players see who is protected. The rules (countdown, hold, protection) are match.md "Death and respawn" and "Spawn protection"; this is their presentation. It reads `Respawns` only (every peer keeps the countdowns and protections), so nothing new is sent or recovered.

**Respawn view (`RespawnCamera`, `game/look/respawn_camera.gd`, driven by `RespawnCues`):**
- While the local player counts down, the view moves to its spawn's respawn view (`MatchWorld.respawn_view`: behind and above the spawn; a generated arena's validated line of sight, PBZ-085/PBZ-088), looking at the character's chest. The player's own character stands there and blinks with the countdown (`Respawns.BLINK_HZ`, 6 Hz).
- Over the countdown the camera eases 18 % of the way toward the character (`DOLLY`). In the last 0.35 s (`GLIDE_MS`) it glides into the player's own eyes (position, rotation and field of view), so control returns in first person without a cut.
- It shows the world-view character, head and marker included (`PlayerCamera.SELF_LAYER`), never the first-person view model. Not a killcam and no third-person play: the player is held meanwhile, and looking around turns the character and sets where the glide ends.
- The crosshair, interaction prompt and aiming aids (ammunition warning, chain meter) hide while it shows. The death notice ("Eliminated by Bob.") stays at the top.
- The view hands back to the player's camera at the respawn and whenever the countdown ends without one (a new arena, the end of the match).

**Countdown (`RespawnCues`, `ui/hud/respawn_cues.gd`, part of the match HUD):**
- Above the crosshair: a ring in the player's colour (`Groups.skin_color`; gold without one) on a dark disc, draining over the countdown, around a large "3", "2", "1".
- Each number pops in, and it blinks with the character (half strength while the character is hidden). "RESPAWNING" sits under the ring, and the screen's edges darken.
- Never "0" (a client's clock may reach the end a moment before the host's respawn arrives). At the respawn, "GO!" pops in gold in the ring's place for 0.7 s.
- Everything stays above the crosshair, below the notices and vote line, and apart from the status plates at every window shape (layout probe).

**Protection (owner):** after GO, a badge in the same place:
- a shield, "PROTECTED 3" … 1 (never 0) in cyan, a bar draining with the time left, and "Firing ends it";
- the screen's edges glow cyan, pulsing slowly.

In the last second the badge and glow flicker (6 Hz). Both vanish the moment the player fires, predicted from its own shot like `Respawns.protection_text()`; the host's confirmation follows within the round trip.

**Protection (other players):**
- A shield around the character (`ProtectionShell`, `protection_shield.gdshader`, one shared material): an additive bubble with a bright rim, light bands rising through it and a slow pulse. It flickers in its last second (the time left per character: `PlayerCharacter.set_protection_left`, from `Respawns` every frame).
- When it ends by expiry or fire, a sparkle pop where it was (`MovementEffects.burst`, the Effects level's particle share). The pop is decided at the end of the frame, so a protection ended by a death shows none.
- Never on the owner's own character.

**Countdown jumps (fix found while verifying):** when the owner's hold begins (`PlayerCharacter.set_respawning`), its jumps are full again, with coyote time for the drop onto the pad. The death's teleport (which resets the life) and the countdown are separate messages. A physics tick between them, above the spawn pad, let coyote time run out and showed one jump charge too few for the whole countdown. It was seen once in the respawn duel (1 of 4 runs) and fixed; four later runs passed (two plain, one impaired, and one protection run). Gameplay was hardly affected: the player landed and got its charges back at the respawn.

**Sounds (PBZ-149, audio.md "Match, interface and aura cues"):** a soft tick at each of 3, 2, 1 and, at GO!, air rushing up with a glassy shimmer as the shield forms (`RespawnCues`, 2D); when the protection ends by time or the player's own shot, the shield's pop (2D; never at a death); another player's shield pops audibly where it was, beside its sparkle pop. No announcer call for a respawn: the round's countdown has those.

**Tests:**
- Unit `test_respawn_cues`:
  - the camera's path: it starts at the respawn view, eases toward the character and ends exactly on the player's eyes;
  - in a world with the local player at its spawn: during the countdown the respawn view is current (0.0 m from the spawn's view, facing the character, the view model excluded), with "3" and "RESPAWNING" and no badge;
  - the number blinks with the character (both phases seen), reading "2" halfway;
  - the view glides into the player's eyes (1.5 m of 4.7 m left at 0.15 s), and the player's camera is current again at the respawn with "GO!";
  - then "PROTECTED 3" with a full bar above the crosshair, "PROTECTED 1" flickering in the last second, and gone at the player's own shot;
  - another player's shield uses the shader with its time left, never shows on the player's own character, and pops once when it ends but not at a death.
- `ui_layout_probe` (real App, solo ENet match): at the seven window shapes the ring, number and caption, then the badge, stay apart from the status plates and a long death notice; the crosshair hides and the respawn view is current; the player's camera is back after it.
- ENet duels `respawn`, `respawn_impaired` and `protect` PASS (rules unchanged).

**Decisions:** PBZ-139:
- The view comes back through a short glide rather than a cut, so the player keeps its bearings at the moment control returns.
- The countdown and the badge share one place above the crosshair, one after the other (GO! between). The aiming area stays clear and the eye does not travel.
- The owner's protection shows as a badge and screen edges rather than a bubble in first person, which would tint the whole view while aiming. Others see the bubble.
- The ring takes the player's own colour, so the death screen says whose spawn it is in team play.

**Outstanding checks:** PBZ-139:
- NOT RUN headless: the GPU look of the respawn view, shield and edges.
- HUMAN TEST REQUIRED: readability at a glance during real deaths (SES-04, SES-05).

## Round intro: loading screen, overview and countdown (PBZ-138)

**Purpose (GAME.md §3 steps 4–5 and §9.5, PROCEDURAL_GENERATION.md pre-round loading policy, GEN-13, GEN-17, UI-01):** what players see from the end of one round to the start of the next:
- the loading screen while the arena loads;
- the 20-second overview circling the new arena with its facts and seed;
- the synchronized countdown into live play.

Presentation only: everything reads replicated state (MatchPhases, MatchArena, Session, the built arena). Nothing new is networked or recovered. The phases, barrier and timeout are match.md "Match phases" and "Arena lifecycle".

**Loading screen (`ArenaLoadingPanel`, `ui/hud/arena_loading_panel.gd`, part of the match HUD):**
- Shown while the round's arena loads (phase LOADING), and while this PC still loads an arena the round already plays in (a late loader after the timeout).
- Layout: the menu sky backdrop (the old world is gone) under a centred panel with:
  - the round ("ROUND 3/10", "ENDLESS"), "PREPARING THE ARENA" (or "LOADING THE ARENA" for a late loader) and a sweeping paint stroke;
  - the seed once the host has chosen it, and "PLAYERS READY 2/3";
  - every player's row (`LoadingRoster`, `ui/widgets/loading_roster.gd`): colour chip, name and state in words, coloured but never by colour alone. The states are READY, GENERATING, CHECKING, RECEIVING THE LAYOUT, LOADING, FAILED, "AWAY · PLACE KEPT" and "LATE · JOINS WHEN LOADED";
  - the wait: who is awaited and how long until the round starts without them. The countdown is the arena timeout (`MatchArena.timeout_ms`) less the loading phase's time on the host clock; afterwards it says that the round started without them, or, for a late loader, "you join it as soon as your arena is ready, in your own place".
- No buttons: the chat, menus and scoreboard work above it.
- The match load (Session LOADING, before the match HUD exists) keeps the progress screen, whose roster now uses the same rows (session loaded flags plus each loader's stage).

**Overview (`CinematicPanel`, `ui/hud/cinematic_panel.gd`; camera `ArenaCinematic`, `game/look/arena_cinematic.gd`):**
- Opening and closing:
  - opens by itself when the overview phase begins on a PC whose world holds the round's arena; a zero-length overview (developer test timings) shows nothing;
  - closes when the phase ends;
  - the match HUD syncs it on every phase and arena change and every frame, so it switches in the same frame.
- Camera: one full circle (360°) around the arena in the overview's length. Its position comes from the overview's progress on the host clock, so every player sees the same shot at the same moment; a host change pauses it with the phase.
  - Framing (`frame_of`): a generated arena's terrain box (a hand-made scene's mesh box). The distance is 1.05 × the radius + 8 m, at least 12 m, inside the playable bounds' circle, which the backdrop scenery never enters. The height is above the highest terrain by 0.35 × the radius (at least 6 m), with a slow rise of 0.1 × the radius. It looks at a point 30 % of the way from the lowest walkable ground to the top. The start angle comes from the seed.
  - In the last 1.6 s (`BLEND_SEC`) the camera glides into this player's own view (position, rotation and field of view), and the panel fades out with it. The countdown then begins from the player's own eyes.
  - It shows the world-view characters and never the first-person view model (`PlayerCamera.VIEW_MODEL_LAYER`). Portal views render from it while it is current.
- Panel:
  - letterbox bars (52 px), with the round and "STARTS IN 14" in the top bar and "Movement and firing unlock at GO · Tab: scoreboard" in the bottom bar;
  - a card on the right between the bars, away from the chat at the bottom left (the status plates are hidden meanwhile). It shows the arena's name, the facts (`ArenaFacts`, `game/arena/arena_facts.gd`) and the seed with **Copy seed** and **Save seed**.
- Facts: biome, layout and size with its class, gravity ("Normal", "Low · ×0.5"); objective ("Eliminations only", "One hill", "Moving hill · 4 spots", "3 hills"); hazards (lava, collapsing bridges, wind, fans, ice, water, with counts); movement features (launch pads, moving platforms, portals); loot.
  - Loot counts money and chests; hidden stashes and parkour treasures are only mentioned ("Hidden loot to find"), never counted or located (GAME.md §9.5).
  - The four short facts sit side by side in pairs.
  - PBZ-164 (GAME.md §17 "Generation fallback … announced clearly to every player"): when the arena is the seed's fallback layout (`GenDescriptor.fallback`, replicated with the descriptor), a NOTE line comes first: "This seed's arena failed its checks, so its simpler fallback layout is used." (`GenResult.FALLBACK_NOTICE`). The host also posts it in the chat with the seed. The layout probe's longest card includes it.
- Name: a word of the biome and a word of the layout chosen by the seed ("Frostbite Isles", "Neon Shrine"). Original word lists, the same on every peer; a hand-made scene shows its file name.
- Seed buttons (`SeedLibrary`, generation.md "Seed library"):
  - Copy puts the arena's token on the clipboard: it reproduces this exact arena;
  - Save adds the arena to this profile's seed library under its name; the second time it says "Already saved as “…”";
  - the answer shows under the buttons.
- Input:
  - while open the panel frees the cursor for the buttons (`App.push_modal_panel`, released the moment it closes): gameplay input is off, and nothing moves or fires before the round anyway;
  - a controller focuses the buttons;
  - Tab opens the scoreboard over it; Escape opens the menu.

**Countdown (`MatchHud.countdown_text`):** in the centre, "3", "2", "1" through the countdown phase, then "GO!" for 0.9 s once live play begins (a round or the endless arena). Each change pops in. Nothing shows after a host change or a return mid-round. The phase line under the clock still shows the round's state.

**Tests:**
- Unit `test_round_intro`:
  - facts and names of three generated arenas, with hidden loot only mentioned, plus the text of every objective mode and gravity;
  - the orbit around the three arenas (broken ground, city blocks, open field): one full turn, inside the bounds' circle, 8 to 13 m above the terrain, never in collision (a sphere query at 101 points), 36 to 48 m clear of the backdrop scenery, always facing the centre; the glide ends exactly on the player's view;
  - the overview panel: camera current and on its orbit for the host clock's progress, the view-model layer excluded, 8 facts, the seed and "STARTS IN 15"; Copy and Save (under the name, once, into a test library); the fade in the glide; closing at the countdown with its camera freed;
  - the countdown text (3, GO!, nothing later);
  - the loading screen: rows ready, generating and away; "1/2"; the timeout wait; a late player; a late loader's own screen; hidden once this PC holds the arena.
- Probe `intro_live_probe` (headless, a solo ENet match through the App; 4 s overview, 1 s countdown, two maps), 11/11 PASS:
  - the overview opens over the generated arena with the cinematic camera current and on its orbit, turning 90° in 1 s of 4 s;
  - card, status plates hidden, input off, controls locked;
  - at the countdown the panel closes, its camera is freed and the player's camera is current; the centre counts "1", then "GO!" with input back;
  - the loading screen covers every frame of round 2's load;
  - round 2's overview circles the new arena.
- `ui_layout_probe`: at all seven window shapes, the overview (also with the longest possible card) lies between the bars and apart from the chat, clock and hint; the loading screen fits, also with eight long names.

**Decisions:** PBZ-138:
- The camera follows the host clock rather than a local timer, so players can talk about what they see; only the glide's end is each player's own.
- It circles inside the bounds' circle and above the terrain instead of testing collisions as it flies: the scenery never enters that circle and nothing rises above the terrain box, so the path is clear by construction (and checked by the test).
- The overview frees the cursor for the seed buttons, like the shop: no new key bindings for copy and save.
- Arena names come from seed-chosen word pairs rather than stored names, so every peer and every saved seed shows the same name without new data on the wire.
- Treasure stays secret: hidden loot is mentioned, never counted or located.

**Outstanding checks:** PBZ-138:
- NOT RUN headless: the GPU look of the overview (the shot's composition at each arena size, the glide), readability of the card over bright arenas, and the overview's frame cost.
- Clipboard use in a real window: HUMAN TEST REQUIRED (headless runs have no clipboard).
- The loading screen over real EOS with a slow PC: HUMAN TEST REQUIRED (GEN-17).

## Main-menu scene and animated logo (PBZ-125)

**Purpose (ART_DIRECTION.md §8 after `Main Menu.png`, GAME.md §15 "main menu must have a moving background", UI-01, UI-10):** the menu's background actually moves: a live scene of floating islands, waterfalls, clouds and stickmen firing paint arcs, built from the game's own kits, and a logo that shines and splashes. Presentation only: its own world, no collision, nothing networked. Recorded local reordering: PBZ-125 runs after PBZ-133 and PBZ-180 so it can reuse the character and environment kits (`docs/run/STATUS.md`).

**Scene (`MenuWorld`, `game/look/menu_world.gd`):**
- Seven floating islands (`ISLANDS`): a grass, snow or alien slab on a soil band over a cluster of downward rock spikes with boulders on the rim (`island_mesh`, PropKit shapes), each with props of its biome's kit on top and two with a tree. Each bobs up and down (0.35 to 0.9 m, every 5.4 to 12 s) and tilts slightly. Two lie far back for depth.
- Four waterfalls pour off island rims toward the camera (`waterfall.gdshader`: streaks running down, a foamy lip, soft sides, thinning into spray), each fed by a pool (the toon water of PBZ-180).
- Fourteen clouds (the cloud biome's cloud banks and puffs): nine in a cloud sea below the islands, five far away and high, drifting along +x and wrapping around.
- Four stickmen (the PBZ-133 rig holding the stock marker, 1.5 times their match size so they read at this distance) in two team colours (the interface's paint orange and cyan), two on the main island and one on each of two others. Each faces its current enemy (the target changes every 6 s) and fires every 1.2 to 2.8 s: the rig's fire action, then a paint ball from its muzzle on a real gravity arc (9.8 m/s², 0.9 to 1.5 s of flight) to a point on the enemy's island, or at the enemy itself 35 % of the time.
  - A landing ball bursts into paint (`MovementEffects.burst`); a ball aimed at a stickman makes it flinch (the rig's hit action), the others leave a splat on the island (the PBZ-137 splat shader) that fades after 8 s.
  - At most 12 balls fly at once (the nodes are reused) and 16 splats exist (the oldest reused). Every 5 to 10 s a stickman hops.
- The camera drifts slowly around its eye point while looking at the islands; everything sits on the right of the view, where the menu's button column leaves room.
- A fixed seed (`SEED`): the scene plays the same way every launch. `step(delta)` advances it; `running` pauses it.
- Light: a warm sun, a sky-blue ambient light and light depth fog for distance; the background is transparent.

**Viewport (`MenuScene`, `ui/widgets/menu_scene.gd`):** a `SubViewportContainer` over the sky backdrop (`MenuBackdrop`) in `App`'s menu background, so the backdrop's sky and rays show around the islands. Its `SubViewport` has its own world and a transparent background and takes no input. The container draws the viewport only while it is visible (it switches the viewport's updates off when hidden) and the scene plays only while visible: `App` hides the menu background during a match, so nothing of it renders or runs then. Half resolution when the `graphics/effects` level is low (`SHRINK`), the main view's 3D anti-aliasing.

**Logo (`AnimatedLogo`, `ui/widgets/animated_logo.gd`, in the main menu's column):** the owner's logo (PBZ-124)
- bobs gently (4 px, every 3.2 s);
- a diagonal shine sweeps across it every 4.5 s (0.9 s) with a 3 % pulse;
- a glint runs around its gold ring swoosh every 3.4 s (`logo_shine.gdshader`: an ellipse fitted to the ring, lighting only gold pixels);
- paint splashes in the interface's paint colours (`UIPalette.PAINT`) pop out from behind its edges with droplets flung outward and fade (0.8 s, at most 6, a fixed seed).

**Tests:**
- Unit `test_menu_scene`:
  - the scene: 7 islands, 4 waterfalls, 14 clouds and 4 stickmen holding markers, no collision object and no geometry with the default material; in 20 s of play 37 shots, 11 hits, 24 splats and 8 hops with at most 4 balls in flight; the main island bobs 0.9 m, clouds drift, the camera moves; an arc lands exactly on its aim; after two more minutes 5 ball nodes and 16 splat nodes (pools bounded); two scenes play identically;
  - the viewport: its own transparent world without input, the shrink of the effects level, drawn and playing while shown, neither while hidden;
  - the logo: shine timing and pulse, the glint moving, a 4 px bob, splashes popping and bounded.
- Unit `test_menu_screens` still passes (the main menu with the animated logo; no colour code in the screen scripts).
- `ui_layout_probe` (headless): only the 7 known F3 diagnostics failures (PBZ-152); every screen otherwise fits. `menu_live_probe`: 10/10 PASS.

**Decisions:** PBZ-125:
- Staged combat on floating islands, following `Main Menu.png`, from the game's own models and effects rather than a separate asset set; a scripted scene, not bots (nothing plays the game).
- A transparent 3D layer over the existing 2D sky backdrop instead of a 3D sky, so the menu identity of PBZ-126 stays and the 3D cost is only islands, clouds and four stickmen.
- The logo animates the owner's bitmap (shine, ring glint, bob, splashes behind it) instead of redrawing it.

**Outstanding checks:** PBZ-125: the GPU look of the scene and logo (shader compilation on the GPU, composition behind the menu at each window shape, readability of the buttons over it) and its frame cost while the menu is open are NOT RUN here (headless only). Look and feel: HUMAN TEST REQUIRED (UI-01).

## Environment art (PBZ-180)

**Purpose (ART_DIRECTION.md §6 "reusable stylized modular kits per approved biome", GEN-06, GEN-08, PERF-03, PROCEDURAL_GENERATION.md §3 "a post-validation decorative pass may add noncolliding visual detail"):** generated arenas look finished: every biome has its own props and set dressing, and every hazard, traversal element, station, loot item and objective zone has a finished look instead of a development shape. Presentation only: nothing here has collision, enters the arena signature or is networked; the generator's validation (paths, spawns, reachability) never sees it.

**Prop kits (`PropKit`, `game/look/prop_kit.gd`):**
- Original low-poly prop meshes built once from primitive shapes (spheres, cylinders, cones, blades, sticks, crystal shards) merged into one `ArrayMesh` each, with vertex colours, shared by every arena (cache by kind and biome).
- Per biome (`KITS`): scatter props for walkable ground and large backdrop scenery.
  - grassland: grass tufts, flowers, bushes with berries, pebbles; backdrop hills, round trees, floating islands;
  - snow: snow mounds, small snowy pines, ice shards, pebbles; backdrop snow-capped peaks, tall pines;
  - rocky: pebbles, rocks, dry shrubs, sparse tufts; backdrop mesas, spires;
  - alien: glowing mushrooms, crystal clusters, coral, pebbles; backdrop spires, floating islands, crystal towers;
  - cloud: cloud puffs, flowers, crystals, tufts; backdrop cloud banks, floating islands.
- Flower, mushroom, crystal and coral colours come from the biome's accents (`ACCENTS`).
- `prop_toon.gdshader`: the same three toon bands as the terrain's `toon.gdshader`, vertex colours, a soft rim, an optional glow (mushrooms, crystals), and foliage sway: the vertex alpha holds each vertex's sway weight (tips of blades, petals and leaves move, bases and stones stay), driven by time and world position.
- No scatter prop is taller than `SCATTER_MAX_HEIGHT` (1 m) at its largest scale, so a standing player is never hidden behind one.

**Set dressing (`ArenaDressing`, `game/arena/arena_dressing.gd`; node "Dressing" of `GeneratedArena`):**
- Seeded from the arena's request (`GenDescriptor.request_bytes()` with its own label), with stable ordering, so every peer dresses the same arena the same way.
- "Scatter": points sampled by area on up-facing faces (normal y above 0.8) of the ground, snow, sand, rock and path pieces (`SURFACE_WEIGHTS`: paths and rock less, ice never), `SCATTER_PER_M2` 0.1 per m², at most `MAX_SCATTER` 2000.
  - Skipped: where another piece's box covers the point just above it (something stands on the surface; hills' boxes don't count), and within the exclusions: spawns 6 m (their stations included), objective zones and every feature's footprint plus 1 m (`FeatureKit.reach`: pads, water, ice, wind, fans, platform and bridge paths, portals and the area in front of them), pad landing points 2.5 m, loot 1.5 m, lava plus 1 m; each within 8 m vertically.
  - Each prop stands upright, leaning a little with the slope, turned and sized at random within its kit's scale range, with a slight shade variation (instance colour).
  - Drawn as one `MultiMeshInstance3D` per prop kind and 24 m chunk, fading out beyond `SCATTER_RANGE` 90 m (visibility range), no shadows.
  - The amount is a prefix of the seeded list by the `graphics/effects` level (`GraphicsSettings.EFFECTS.decor`: low 0.35, medium 0.7, high 1.0), so lower settings draw fewer of the same props.
- "Backdrop": `BACKDROP_COUNT` 26 large props of the kit in a ring around the arena, 14 to 70 m beyond the bounds' circle plus the prop's own size, so none is inside the playable bounds. Ground scenery stands at the lowest walkable level; floating islands and cloud banks float around the arena's height.
- "Void": a mist layer 1.5 m above the elimination floor, four times the bounds' size (`void_mist.gdshader`: slowly turning bands of the sky's horizon colour over its abyss colour, fading at the rim), so a drop off an island reads as a bottomless fall.

**Feature looks (`FeatureLooks`, `game/look/feature_looks.gd`, used by `GeneratedArena`):**
- Lava: `lava.gdshader`, molten bands drifting under breaking dark crust plates, glowing (emission, bloom) and pulsing; world space, so neighbouring pools flow together.
- Water: `water.gdshader`, translucent toon water lighter where drifting noise lifts it, moving ripple lines and a foam band along the basin's edges (its size in metres keeps the band's width), glossy toon specular.
- Wind zones: streak particles flowing downwind through the whole box (count by volume, 8 to 40, scaled by the `decor` share) and three chevron strips on the ground (`chevrons.gdshader`) running downwind.
- Fans: a metal housing with turning blades (`Spinner`) at the base and streaks rising through the column.
- Launch pads: a metal plate with lights and a glowing core, chevrons running toward the target (the horizontal launch heading) and a target ring at the landing point (`target_ring.gdshader`: an outer ring, turning ticks and pulses closing in). The nodes keep their names ("Arrow", "Landing").
- Moving platforms: glowing edge trim and four hover thrusters underneath ("Trim").
- Collapsing bridges: cracks over every tile (`cracks.gdshader`, varied per tile), shaking during the warning as before, and a burst of stone dust where a tile drops after its warning (`CollapseBridge.dress`, `MovementEffects.burst`, bounded by its `MAX_BURSTS`). A tile already down when the bridge is built (after a reconnection) drops no dust.
- Portals: a glowing border and five runes around each opening in its group's colour ("Portals/Trim_<id>"); the surfaces stay `portal_surface.gdshader` (PBZ-103).
- Refill stations: beside each spawn, a gas rack with two bottles banded in gas cyan, a rail and a post with a lit nozzle ("Stations/Station<k>", 1.3 m to the spawn's right, inside its level pad). The ground pad decal and its glow are unchanged (PBZ-136).
- Loot: two gold coins turning (loose), a wooden chest with a round lid, gold bands and a lock, a metal locker with vents and a gold handle, a cloth pouch tied with a gold band (stash, with its faint light) and a large golden chest with gems (treasure, with its light).
- Objective zones: the ground ring is a dashed ring texture (solid outer band, dashed inner band, faint fill), the wall fades upward (`zone_wall_fade`), and six lamps stand on the rim, lit in the zone's tint (`show_zone`; hidden on a moving hill's preview). The ring and wall keep their tint and transparency rules (PBZ-106, PBZ-107).

**Tests:**
- Unit `test_arena_dressing`:
  - every biome kit's props build with vertex colours; scatter props at most 1 m tall at their largest scale; unknown kinds and biomes are handled;
  - four generated arenas: two builds give identical transforms; 1526 scatter props, all clear of spawns, zones, loot, features and lava and at most 1 m tall; the low effects level draws a 35 % prefix; the backdrop lies outside the bounds' circle; the void mist sits 1.5 m above the floor; no collision object anywhere in the dressing. Dressing build 7 to 22 ms per arena (headless);
  - an arena of every topology family: its dressing, one gas rack per spawn within its level pad, no collision on either, and no geometry drawn with the default material (TESTING.md GEN-06);
  - cracked collapse tiles; pad, fan, platform, portal, station, zone and loot models without collision; turning fan blades and coins; airflow streak counts bounded.
- Existing arena tests still pass: `generated_arena`, `gen_pads` (pad trigger, "Landing" position), `gen_platforms`, `gen_collapses`, `collapses_state`, `gen_portals`, `portal_views`, `gen_objectives`, `objective_occupancy`, `objective_removal`, `objective_relocation` (zone ring and wall tint), `gen_loot`, `loot_pickups`, `lethal_hazards`, `arena_look`, `graphics_settings`.
- Compile 301/301.
- E2E `full_gen` ENet pair (every feature forced on both peers): PASS on host and client, no script errors; the 174 m cloud-islands arena with lava, a pad, a platform, a bridge, four portals, a hill and loot built its nodes in 91 ms.

**Decisions:** PBZ-180:
- Props are procedural low-poly meshes with vertex colours instead of imported models or textures: no asset pipeline or third-party files, one material per glow and sway pair, and they match the terrain's toon bands.
- The dressing is a cosmetic pass outside the definition and signature (PROCEDURAL_GENERATION.md §3), seeded from the request rather than the definition so a host's transferred layout dresses the same.
- Scatter props have no collision and stay at most 1 m tall, and keep clear of every place play needs; the effects level takes a prefix so lower settings show fewer of the same props.
- Lava, water, chevrons, target rings, cracks and void mist are small procedural shaders without textures; feature models reuse the prop builder.
- The zone wall and ring keep `StandardMaterial3D` and `Decal` so the objective runtime's tinting (PBZ-106, PBZ-107) is unchanged.

**Outstanding checks:** PBZ-180: the GPU look of every biome's dressing, the feature shaders and models (shader compilation on the GPU, readability, density, sway, sorting of the transparent water, mist and chevrons) and the frame-time cost of the scatter are NOT RUN here (headless only; PBZ-159 measured the densest arenas' CPU frame with every scatter prop at 0.14–0.18 ms, "Dense effects profile"). Look and density: HUMAN TEST REQUIRED.

## Impact, elimination and loot effects (PBZ-148)

**Purpose (GAME.md §13.1, §14, §15, ART_DIRECTION.md §9, §10, UI-05):** every impact, elimination, ring-out, objective removal and loot pickup has its own visible and audible effect in the world, distinct in shape and word as well as colour, and bounded under sustained fire.

**Code:** `game/combat/impact_effects.gd` (`ImpactEffects`, one per match world, `MatchWorld.impact_effects`), new burst kinds and `pooled_emitter` in `game/player/movement_effects.gd`, the calls in `game/combat/projectiles.gd`; sounds: audio.md "Impact and feedback sounds".

| Event | Effect (every peer unless noted) |
| --- | --- |
| Ball on scenery | droplets springing off the surface along its normal in the shooter's paint colour (pooled `splash`, 8 particles), beside PBZ-137's splat decal |
| Ball on a character | paint spraying away from the body in the shooter's colour (pooled `hit_spray`, 14), beside PBZ-137's splat on the body and PBZ-134's flinch; an enemy headshot adds a burst of little gold stars (pooled `head_star`) |
| Elimination | PBZ-134's paint burst and the stickman popping away (other peers), now with its sound |
| Void ring-out | a bright orange star flash where the player fell out (`star` burst: sparks flung in every direction, slowing) |
| Lava | white steam billowing up and glowing embers thrown out where the player fell in (`steam`, `ember`), beside the pop |
| Objective removal | a flat cyan ring of sparks racing outward around the removed enemy's feet (`ring`), on the remover's peer (the removal is the remover's own feedback; nothing is sent for it) |
| Loot pickup | gold glints tossed up from the item and falling back (`coins`), more for chests and the treasure |

Rapid impacts reuse a fixed pool of one-shot emitters per kind (`SPLASH_POOL` 10, `HIT_POOL` 8, `STAR_POOL` 6, fired again with `restart()`, their particle counts scaled by the Effects setting), so sustained fire creates no nodes; the rarer bursts go through `MovementEffects.burst` and its `MAX_BURSTS` budget.

**Kill feed (`ui/hud/kill_feed.gd`, `KillFeed`, in `MatchHud`):** every elimination of the match in the top left corner on every peer, from `Combat.eliminated`: "Ann KILL Bob", "Ann HEADSHOTS Bob", "Ann RING OUT · LAVA Bob", "Bob FELL INTO THE VOID" when nobody is credited. The cause is a word in its feedback colour (`FeedKill` red, `FeedHead` gold, `FeedRingOut` orange; theme variations from `tools/art/build_theme.gd`), the local player is "YOU" in gold (`FeedYou`), names `FeedName`. At most 4 lines, newest at the bottom, each fading after 6 s. It sits under the FPS and ping lines when those show and hides under the F3 overlay; it stays left of the clock plate (long names are cut with an ellipsis to their share of the room) and hides when the window leaves it less than 140 px. The victim's own notice under the clock plate stays.

**Tests (PBZ-148):** unit `test_impact_effects` and `test_kill_feed` (a word and style per cause, four lines with the newest last, YOU in gold, a long name cut left of the clock plate, hidden under F3 and when too narrow, lines fading out, every elimination fed by the HUD, no colours of its own, the theme's styles) → PASS. `ui_layout_probe` "HUD plates apart" now fills the feed with four long lines: apart from the plates, chat, banner and chain at all 7 window shapes (it may hide only when the room is under its minimum) → PASS; the probe now lays out the chain meter as in play before measuring (its own processing is paused there, which left the meter at the corner where the feed now is).

**Decisions:** PBZ-148:
- **Pooled emitters for impacts, one-shot bursts for rare events.** Impacts can arrive at well over a hundred a second with eight markers; reusing a few emitters bounds both the nodes and the particles, and a reused emitter cut short by the next impact is invisible in a spray. Eliminations, removals and loot are rare and keep the shared burst budget.
- **The removal effect only for the remover.** The removal is credited by the host and announced only to its actor (CombatFeedback); the knockback itself is visible to everyone. A message for others' removals would add wire traffic for a cosmetic.
- **The victim hears a stinger instead of the world sound** of its own death: its view leaves for the respawn view at once, and a 2D cue says plainly what happened.
- **A kill feed** for everyone's eliminations, named by cause (combat.md deferred its wording to this task). Top left keeps the centre clear for aiming; words, not colour alone.

**Outstanding checks:** PBZ-148: the effects as drawn by the GPU (droplet and spray size, star flash, steam, ring, glints) and the kill feed on screen NOT RUN (headless only); readability under sustained fire and the sounds: HUMAN TEST REQUIRED (UI-05, UI-09).

## Dense effects profile (PBZ-159)

**Measurement (TESTING.md PERF-03; `render_load_probe`, regression `render_load`; testing_diagnostics.md "Render load"):**

- *Arenas:* seeds 4100 and 868 at 8 players with portals forced, built at the high effects level, so every scatter prop is drawn.
- *Load, at each effects level with portal views high:*
  - eight characters at Super God Man! (the highest aura), each hit ten times;
  - the scenery splat pool filled to twice its budget at 2,500–7,500 splats a second (uncapped frames).
- *Measurement:* one process, headless, on this PC (Intel i5-7600K, Windows 10). Frames are timed by the wall clock with no frame limit and no headless frame sleep (`OS.low_processor_usage_mode_sleep_usec` 0), so a frame lasts as long as its CPU work. The engine's `TIME_PROCESS` monitor holds the worst frame of each second and is not used.

| Effects level | Aura parts (8 characters) | Frame, all of it | Characters alone | Arena alone | Pools |
| --- | --- | --- | --- | --- | --- |
| low | 64 nodes, 136 particles | 1.16–1.19 ms mean, max 2.3 | 1.01–1.03 ms | 0.15–0.16 ms | 256 splats drawn of 720 added |
| medium | 72 nodes, 296 particles | 1.19–1.20 ms, max 2.3 | 1.02–1.07 ms | 0.14–0.18 ms | 512 of 1200 |
| high | 72 nodes, 480 particles | 1.23 ms, max 2.4 | 1.02–1.06 ms | 0.15–0.17 ms | 1024 of 2160 |

**Reading:**

- Eight characters cost about 0.11 ms each on the CPU (rigs, animation, outlines).
- Their top auras, full character paint and the splat churn add 0.12–0.21 ms on top, so the effects levels barely change the CPU frame.
- Adding a splat takes 4–6 µs.
- Memory grows 4.5–6 MB with the eight characters and their effects, and returns when they are removed.

**Bounds verified (every level, both arenas):**

- character splats at 6 (`CharacterPaint.MAX_SPLATS`) after ten hits;
- the scenery pool at its budget, the oldest replaced;
- past `decal_fade_end_seconds` no splat is left on the scenery or a character;
- an aura reset (`set_aura(NORMAL)`, as on death and at round end) removes the aura's nodes;
- no collider added by auras or paint;
- after removal the node count returns exactly to its baseline, with no new orphan.

The baseline is taken after a warm-up that makes the shared first-use pools. Nodes are counted 2 s after removal, once every `MovementEffects` burst has freed itself; a census by parent and class is printed when nodes remain.

**Not measured here:** the GPU (additive transparent aura quads, up to 480 particles at high, 1024 splat quads, the scatter's shaders) at 1920 × 1080: NOT RUN (headless only), HUMAN TEST REQUIRED (PLAYTEST.md). Eight players' worth of paintballs and trails in flight were measured on the CPU by PBZ-158 (combat.md "Maximum fire-rate load").

**Decisions:** PBZ-159:

- A single-process probe with a SubViewport the size of the target screen, rather than another eight-process group: the views' planning depends on the screen and the camera, not on the network.
- Frames timed by the wall clock with the headless frame sleep off, rather than the engine's monitors.

## Asset provenance

| Asset | Origin | Licence |
| --- | --- | --- |
| `game/look/*.gdshader`, biome palettes (`BiomeLooks`) | Written for Painting Ball Z during PBZ-083 (no external sources, no textures) | Project-owned |
| `game/look/toon_character.gdshader`, `game/player/model/*` (character and equipment meshes, colours) | Written for Painting Ball Z during PBZ-133 after the owner's character and equipment concept sheets (procedural geometry; no external sources, no textures) | Project-owned |
| Announcer lines `assets/audio/announcer/call_*.wav` (40 calls, three kill takes) | Spoken offline by the Windows built-in voice "Microsoft David Desktop" (System.Speech, `tools/audio/speak.ps1`) from texts written for Painting Ball Z, then stylized by `tools/audio/make_announcer.py` (numpy, scipy: equalization, compression, doubling, a generated ducked reverb); no other samples or recordings (audio.md "Announcer") | The redistribution terms of speech generated with the Windows voices are NOT verified (ART_DIRECTION.md §15.4): private playtest builds only; replaceable through the library |
| Aura, interface and match sounds `assets/audio/aura/*.wav`, `assets/audio/ui/*.wav` (click, select, confirm, back, notify, error, purchase), `assets/audio/match/*.wav` (countdown, round end, respawn, shield), `AnnouncerVoice`, the cues in `MatchHud`, `RespawnCues`, `HitFeedbackView` | Synthesized for Painting Ball Z during PBZ-149 by `tools/audio/make_sfx.py` (numpy, scipy), groups `aura`, `ui`, `match`; no samples or recordings; code written for the project | Project-owned |
| Feedback and impact sounds `assets/audio/feedback/{hit_body,hit_head,hit_kill,hit_ringout,hit_removal,death_self,ringout_self}.wav`, `assets/audio/impact/*.wav` (paint splats, hits and headshots, elimination pop, ring-out star, lava sizzle, removal burst, loot pickups, stash twinkle), `ImpactEffects`, `KillFeed` | Synthesized for Painting Ball Z during PBZ-148 by `tools/audio/make_sfx.py` (numpy, scipy): noise, filtered transients, resonances, sweeps, bells and envelopes computed in code; no samples, recordings or third-party material (audio.md "Generated assets"); code written for the project | Project-owned |
| Movement and environment sounds `assets/audio/movement/*.wav` (jumps, dodges, slide, landings, ice and crumble steps, water; PBZ-164: steps on stone, rock, grass, snow, alien ground, cloud and metal, landings on grass, snow, alien ground and cloud), `assets/audio/environment/env_*.wav` (launch pad, portal whoosh and hum, wind, fan, platform, lava, collapsing tiles), `PlayerSounds`, `ArenaSounds` | Synthesized for Painting Ball Z during PBZ-147 by `tools/audio/make_sfx.py` (numpy, scipy): noise, filtered transients, resonances, sweeps and envelopes computed in code; no samples, recordings or third-party material (audio.md "Generated assets") | Project-owned |
| Marker sounds `assets/audio/marker/*.wav` (shots CO2 and air, dry fire, gas out, reload pour and snap, gas refill), `MarkerSounds` | Synthesized for Painting Ball Z during PBZ-146 by `tools/audio/make_sfx.py` (numpy, scipy): noise, filtered transients, resonances, sweeps and envelopes computed in code; no samples, recordings or third-party material (audio.md "Generated assets") | Project-owned |
| Music: `menu_theme.ogg` "Paint the Sky", `lobby_theme.ogg` "Warm-Up Lap", `combat_a.ogg` "Splat Rush", `combat_b.ogg` "Z Burst" (PBZ-144); `cinematic.ogg` "Showdown Horizon", `round_results.ogg` "Score Check", `shop_theme.ogg` "Upgrade Bounce", `victory.ogg` "Champion Splash", `endless.ogg` "Infinite Splatter" (PBZ-145) (`assets/audio/music/`), `MusicDirector` | Composed and synthesized for Painting Ball Z during PBZ-144 and PBZ-145 by `tools/audio/make_music.py` (numpy, scipy, FFmpeg libvorbis): melodies, progressions, arrangements and every sound computed in code; no samples, recordings, vocals, presets or third-party material (audio.md "Music") | Project-owned |
| `PlayerOutline`, `player_outline.gdshader` (player outlines) | Written for Painting Ball Z during PBZ-143 (code and shader; no external sources) | Project-owned |
| `SeedLibraryPanel`, `EndlessConfigPanel`, `ArenaSeedStrip` (seed library, rotation editor, endless configuration, arena seed line) | Written for Painting Ball Z during PBZ-141 (code and texts; no external sources) | Project-owned |
| `RoundResultsPanel`, `FinalResultsPanel`, `ResultsKit`, `FinalAwards` (results screens, the award names and texts) | Written for Painting Ball Z during PBZ-140 (code and original award names; no external sources) | Project-owned |
| `RespawnCamera`, `RespawnCues`, `protection_shield.gdshader` (respawn view, countdown and protection cues, the shield's look) | Written for Painting Ball Z during PBZ-139 (code and shader; no external sources) | Project-owned |
| `ArenaCinematic`, `CinematicPanel`, `ArenaLoadingPanel`, `LoadingRoster`, `ArenaFacts` (round intro: camera path, panels and the arena-name word lists) | Written for Painting Ball Z during PBZ-138 (code and original word lists; no external sources) | Project-owned |
| `MenuWorld`, `MenuScene`, `waterfall.gdshader`, `AnimatedLogo`, `logo_shine.gdshader` (main-menu scene and logo animation; the logo bitmap itself is the owner's, see below) | Written for Painting Ball Z during PBZ-125 (procedural geometry, shaders and drawing; no external sources) | Project-owned |
| `PropKit` prop meshes and kits, `prop_toon.gdshader`, `ArenaDressing`, `FeatureLooks` models, `lava.gdshader`, `water.gdshader`, `chevrons.gdshader`, `target_ring.gdshader`, `cracks.gdshader`, `void_mist.gdshader`, `Spinner` (environment art) | Written for Painting Ball Z during PBZ-180 (procedural geometry and shaders; no external sources, no textures) | Project-owned |
| `paint_trail.gdshader`, `paint_splat.gdshader`, `PaintMarks`, `CharacterPaint` (paint trails and splats) | Written for Painting Ball Z during PBZ-137 (procedural shaders and geometry; no external sources) | Project-owned |
| `VaporOverlay`, the vapour cloud, air rings, frost puff and pad glow (`MovementEffects`, `GeneratedArena.set_refill_glow`) | Written for Painting Ball Z during PBZ-136 (procedural drawing and particles; no external sources) | Project-owned |
| `MarkerModel.build_pod`, the pod reload animation (`ProceduralHumanoidRig`) | Written for Painting Ball Z during PBZ-135 (procedural geometry; no external sources) | Project-owned |
| `game/player/motion_fx.gdshader`, `MovementEffects`, `EliminationPop` (movement and elimination effects, speed lines) | Written for Painting Ball Z during PBZ-134 (procedural particles and drawing; no external sources, no textures) | Project-owned |
| `game/player/aura_*.gdshader`, aura stages (`AuraLook`) | Written for Painting Ball Z during PBZ-132 from the owner's concept sheet's stage colours (no external sources, no textures) | Project-owned |
| `ui/branding/pbz_logo.png` | Cleaned, resized copy of the owner's `concept_art/Logo.png` (owner-supplied branding, 2026-12-07) made by `tools/art/make_logo.py` (PBZ-124) | Owner's branding |
| `ui/branding/pbz_icon.png`, `ui/branding/pbz_icon.ico` | Drawn by `tools/art/make_icon.py` after the owner's logo (PBZ-124) | Project-owned |
| `ui/theme/fonts/pbz_display.ttf` ("PBZ Display") | Original typeface drawn and written by `tools/art/make_font.py` (PBZ-124) | Project-owned |
| `ui/theme/pbz_theme.tres` | Built by `tools/art/build_theme.gd` (PBZ-124, PBZ-126) | Project-owned |
| `MenuBackdrop`, `PaintStripe`, colour chips | Drawn in code from `UIPalette` (PBZ-126) | Project-owned |
