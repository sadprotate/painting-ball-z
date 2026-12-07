# Painting Ball Z — Art Direction

**Status:** Owner's final artistic direction (2026-12-07), integrated during PBZ-00 preparation. Describes the intended presentation; it is not proof of implementation. Actual assets, pipeline, provenance and measured costs are recorded in `docs/features/presentation.md` once implemented.
**Authority:** Subordinate to GAME.md (creative rules) and the other approved specifications. The written specifications are the absolute authority for gameplay, mechanics, equipment, progression, numerical values and technical requirements. Read this document for art, interface, effects and audio work (in particular PBZ-083, PBZ-124 to PBZ-151 and PBZ-180).

## 1. Source of truth

- The eight reference images in `concept_art/` are artistic inspiration only. When an image contradicts a written specification, follow the specification.
- Implement the tiers, capacities and values that BALANCE.md defines, not those an illustration shows. Example: if BALANCE.md defines more barrel tiers than an image shows, implement the BALANCE.md tiers.
- Never introduce health, armor, mask durability, accuracy or spread statistics, mods or attachment slots because an image shows them.
- Never change round counts, scoring, controls, equipment capacities or other mechanics to match an illustration.
- Illustrations show characters from outside; normal gameplay stays first-person only (GAME.md). Menu backgrounds, the cinematic and results screens may show characters from outside.

## 2. Reference package

The owner confirmed the package complete on 2026-12-07. It is committed at the start of the run (§16) and never included in a playable export.

| File | Shows | Use | Do not implement (conflicts with the specifications) |
| --- | --- | --- | --- |
| `Character Sheet.png` | Stickman fighter, front, side and back views; action pose; head/mask, glove and boot details; marker; team colour variants (red, blue, green, yellow, and also purple, pink, orange, cyan) | **Primary character modelling reference**: proportions, round team-coloured head, black mask with blue visor, thin black limbs, team-coloured torso, gloves and boots, splat emblem | Colours come from the inherited team/FFA colour system; the sheet only guides the palette |
| `Paintball Equipement.png` | Marker, gravity and electric hoppers, CO2 and compressed-air tanks, short and long barrels, three marker, hopper, tank and barrel tiers | Visual language for equipment and for tiers that look different (colour bands, size, electric feed light, gauge on compressed air) | Its three-tier ladders, capacities (~200/300/400), "accuracy", "air efficiency" and "mod slots" bars, "HPA+" tier, tank sizes: use BALANCE.md §5 instead |
| `Hud.png` | Upgrade shop between rounds: category tabs with LB/RB, upgrade cards with prices, selected-upgrade panel with stat comparison, current loadout, wallet, round indicator, team preview, large Ready button, controller prompts | Shop layout ideas (tabs, cards, before/after comparison, loadout strip, Ready button, wallet); the layout is free (owner) | Health/HP, mask durability, armor padding, marker accuracy, respawn-time upgrades, "equip" toggles on permanent purchases, a "utility" category without approved content, "Round 3/7" (the cycle has ten rounds). Prompts follow the active input device, never fixed controller glyphs |
| `Power-up.png` | The seven aura stages from Impressive! to Super God Man! | **Aura reference**: escalating size and intensity, stage colours (light blue sparkles, cyan flames, violet, gold, gold with lifted rocks, pink-orange storm, rainbow with halo), banner typography for announcements | The aura never recolours the character: team colours stay readable. Lifted rocks are particles, never terrain destruction |
| `Arenas.png` | Snowy, rocky alien, floating-island and temple/city arenas; library of holes/pits, cliffs, launch pads, portals, moving platforms, parkour routes, bridges | **Environment reference**: biome palettes, modular rock/ice/stone kits, props (banners, crystals, trees, waterfalls, rope bridges, ruins), readable traversal markers (chevrons, arrows) | Layouts are examples, not maps to reproduce; arenas stay generated, sunny and without weather |
| `PBZ.png` | Red and blue stickmen fighting above a floating ring ("donut") arena; aura, paint trails, head hit with knockback, crown objective zone, treasure chest, banners, paint-covered stone | **Overall quality and mood reference** for combat feedback, paint, knockback, objectives and loot (GAME.md §13) | Flying debris is cosmetic only (no destruction); paint coverage stays within the decal budget and fades (GAME.md §13.1); the camera is illustrative |
| `Main Menu.png` | Logo over a sunny sky with floating islands, waterfalls and stickmen shooting paint arcs | **Main menu background reference** | A static image is not acceptable: the background must actually move (§8) |
| `Logo.png` | "PAINTING" in yellow-orange, "BALL Z" in red with a large Z, thick dark outline, gold orbit ring, paint splashes, red paintball with a star | **Branding reference** (§8) | — |

## 3. Visual identity

Colourful anime-inspired 3D: cel-shaded materials with stepped light ramps and stylized outlines, bright saturated sunny environments, exaggerated arcade combat effects, expressive animation, energetic typography, colourful paint splashes and a playful, exaggerated mood. One shared rendering foundation is used everywhere:
- toon material library;
- outline approach, with a cost per quality level;
- sky and sun lighting;
- colour grading.

Painting Ball Z must look like its own game; no neutral MFT or template visuals remain in player-facing content. Graybox is a development step, never the final presentation (CLAUDE.md §4.1).

## 4. Characters and animation

- Real animated 3D stickmen following `Character Sheet.png`: thin stick body and limbs, oversized round head, full paintball mask, team-coloured parts, proportionally large marker; identical proportions for every player. Hitboxes follow the visible shapes (head largest; GAME.md §13).
- World-view animations (seen by others): idle, run, strafe, jump, dodge, crouch, slide, firing, reloading, knockback/flailing, elimination, blinking spawn state.
- First-person: hands and marker; recoil-free firing feedback (no physical recoil, GAME.md); reload pours paintballs from a pod into the hopper with one hand while the player can keep shooting, partially obstructing the view as specified (UI-08).
- Team/FFA colours and nameplates use the inherited systems (GAME.md §12–13); outlines keep silhouettes readable without through-wall visibility.

## 5. Equipment

Distinct models for each marker, hopper, tank and barrel tier defined by BALANCE.md §5, recognizable by appearance where practical:
- barrel length;
- hopper size and feed motor;
- CO2 versus compressed-air tank, with a gauge on compressed air;
- marker body detail and colour bands.

Visible on the first-person and world models; the shop and results screens use the same models or renders.

## 6. Procedural environments

Reusable stylized modular kits per approved biome (GAME.md §9: snowy, rocky, Earth-like grassland, alien, sunny cloud worlds, floating motes, ancient temples and cities):
- terrain and rock pieces, platforms, structures and cover;
- props and set dressing.

Finished visuals for every hazard and traversal element:
- ice, water and wind/fan volumes;
- launch pads;
- moving and collapsing platforms;
- lethal voids and hazards;
- portals;
- refill stations, loot containers and objective zones.

Generated arenas must look finished, never untextured platforms (GEN-06). Art never weakens determinism, reachability validation, collision accuracy or multiplayer requirements: decoration is placed by the seeded generator with stable ordering, and cosmetic-only props carry no gameplay collision unless designed to.

## 7. Interfaces

Replace the inherited look of every screen, keeping MFT's functional UI architecture, settings sources, focus and navigation:
- main menu, settings, host and join, lobby with team selection;
- loading screens with per-player loading status (GEN-17), pre-round cinematic overlay;
- HUD, scoreboard, pause menu, upgrade shop;
- seed library, round results, final results with awards, endless arena configuration.

Style: colourful anime shapes, energetic display typography, stylized angular panels, paint-themed accents, animated transitions and expressive feedback. Keyboard, mouse and controller navigation everywhere; prompts follow the active device. The shop layout is a free practical choice (§2, `Hud.png` ideas).

## 8. Branding and main menu

- The supplied `Logo.png` is the branding reference. Planned approach: build the in-game logo from a cleaned copy of the owner's supplied logo (background removed, resized), animated in the menu (ring spin, shine, splashes); the original reference file itself stays outside the export. The application icon is derived from the same branding.
- The animated main-menu background is inspired by `Main Menu.png`: a live, moving scene, for example drifting clouds, bobbing floating islands, falling waterfalls and stickmen firing paint arcs. It is built from game assets or a dedicated lightweight scene, never a static image. If it reuses the character and environment kits, PBZ-125 may be reordered after PBZ-133 and PBZ-180 as a recorded local reordering (CLAUDE.md §2.2).

## 9. HUD and feedback

An energetic, information-rich arcade HUD with everything GAME.md §14 and BALANCE.md §11 require. Body hits, headshots, eliminations, ring-outs, objective removals, consecutive hits and aura progression each get distinct visual and audio feedback, never colour alone. The centre of the screen stays readable for aiming.

## 10. Effects and auras

- Exaggerated effects for paint impacts and splats, paintball trajectories, CO2 clouds, reloading, dodging and sliding (speed lines, dust), portals, loot collection and environmental hazards; all bounded by the graphics-quality budgets (BALANCE.md §11).
- Seven aura stages, each more spectacular than the last: Impressive!, Fantastic!, Majestic!, Unstoppable!, Super Strong Man!, Super Strong Man 3!, Super God Man! (`Power-up.png`).
  - Visible to other players on the world model; subtle first-person effects for the local player that never obstruct aiming.
  - Purely cosmetic, with no combat advantage; reset as GAME.md §5 specifies.

## 11. Audio

The complete audio production is original or appropriately licensed:
- energetic anime-inspired rock and electronic music per phase;
- paintball, movement, environment and interface sounds;
- victory cues;
- an enthusiastic, exaggerated, entertaining synthetic announcer (approved by the owner).

Never use audio extracted from commercial games, anime or other media. Everything goes through the existing audio library and settings architecture so any asset can be replaced.

## 12. Quality and performance

Initial target 1920 × 1080 at 60 FPS with scalable graphics and lower-spec support through the inherited graphics settings (CLAUDE.md §6). Use bounded particle, decal and aura budgets per quality level, simple shaders, LOD or culling where useful, instancing for repeated props, and baked or simple lighting compatible with sunny scenes. Visual effects never compromise multiplayer stability. Artistic quality, fun and performance are never claimed without evidence; subjective quality is judged in human playtests.

## 13. Creative autonomy

The owner authorizes ordinary artistic decisions during the run without approval requests: models, textures, colours, animations, sounds, interface layouts and similar. Critique your own work throughout and improve it where reasonably necessary; art tasks may justify more review captures than the usual one or two screenshots (CLAUDE.md §2.3), kept proportionate. The goal is a complete, visually cohesive, playable multiplayer game, not a list of completed programming tasks.

## 14. Production pipeline and tools

Verified on the owner's development PC (2026-12-07; paths are never committed):

| Tool | Use |
| --- | --- |
| Blender 5.2.2 LTS (headless Python) | Models, rigs and keyframed animation, exported as glTF |
| GIMP 2.10 (batch) | Texture painting and processing where needed |
| FFmpeg 9.0.2 | Audio filtering, mixing and encoding |
| Python 3 with numpy and scipy | Procedural audio, music, textures and font atlases |
| Godot 4.7.2 | Shaders, particles, decals, UI themes and screenshot probes (`tests/probes/character_shot`) |
| Windows built-in speech voices (David, Zira) | Possible announcer source (see §15) |
| Audacity | Present, GUI only; not usable in automated work |

- Textures are mostly flat or gradient-ramp toon materials and procedural shaders, which suits cel shading.
- Every asset's origin is recorded in `docs/features/presentation.md`: tool, generation script or source, and licence.

## 15. Known production limitations

1. **No image generator or human artist.** All art is built by scripts and shaders: Blender modelling, procedural textures and Godot effects. Expect a clean stylized look rather than the painterly detail of the illustrations. Human playtests judge the visual quality.
2. **Animation without motion capture.** Keyframed and procedural animation by script; the simple stickman form helps, but subtle animation polish is limited.
3. **Music and sound are synthesized** with numpy, scipy and FFmpeg: electronic and rock-styled arrangements without recorded instruments or vocals. Original and replaceable.
4. **Announcer voices.** The two built-in Windows voices give the most intelligible result, but their terms for redistributing generated speech have not been verified. Fully self-written speech synthesis is clearly original but less intelligible.
   - Planned default: the Windows voices, heavily stylized, used only for private builds.
   - Owner choices: forbid them (then use self-written synthesis), or supply recordings later through the replaceable library.
5. **Fonts.** The repository has no font, and Windows system fonts may not be redistributed.
   - Display lettering: an original angular typeface drawn by script (letters, digits, punctuation) and packed as a font atlas.
   - Body text: Godot's built-in default font.
   - Open-licensed fonts (for example OFL fonts) only if the owner authorizes downloading them.
6. **Downloads.** No third-party assets are downloaded without the owner's explicit permission for the specific files; the default plan needs none.
7. **Visual review is limited** to screenshots and short captures; motion feel, readability in real fights and controller comfort are human playtest items.
8. **Performance.** Cel outlines, auras for eight players, paint decals and portal rendering are the main visual costs, measured on the available hardware only (PERF-01 to PERF-06).

## 16. Reference package at run start

The first run commit (PBZ-001 scope) does the following:
1. Commit the eight images in `concept_art/` to `PBZ-01-PG`.
2. Add `concept_art/.gdignore`, so Godot neither imports nor exports them.
3. Verify every documentation reference to `concept_art/`.
4. Record the package as complete in `docs/run/STATUS.md`.
5. Confirm at export (REL-01) that no reference image is in the build.

## 17. Roadmap coverage

| Area | Tasks |
| --- | --- |
| Rendering foundation and biome looks | PBZ-083 |
| Logo, icon, theme, typography, menus and all screens | PBZ-124 to PBZ-129, PBZ-138, PBZ-140, PBZ-141, PBZ-142 |
| HUD and feedback | PBZ-130, PBZ-131, PBZ-148 |
| Auras | PBZ-132, PBZ-149 |
| Characters, equipment tiers, animation, reload, CO2 | PBZ-027, PBZ-028, PBZ-133 to PBZ-136, PBZ-143 |
| Paint and trajectories | PBZ-137 |
| Environment art pass (props, hazards, traversal, loot, objectives) | PBZ-180 |
| Portals (visible surfaces) | PBZ-103 |
| Music, sounds, announcer, audio routing | PBZ-144 to PBZ-151 |
| Performance of visual load | PBZ-158, PBZ-159, PBZ-163 |
| Final audit against this document | PBZ-164 |
