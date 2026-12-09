class_name UIPalette
extends RefCounted
## Painting Ball Z interface palette (PBZ-124, PBZ-126; presentation.md "Branding, typography and
## interface theme"). One source for the generated theme (tools/art/build_theme.gd) and for the few
## colours the interface draws itself: the menu backdrop, paint accents, colour swatches and the
## roster's status text. Screens never invent colours of their own.

const INK := Color("0d0f26")          ## outlines, shadows, text on gold and orange
const NAVY_DEEP := Color("0a1030")    ## fields, tracks, lists
const NAVY := Color("141d4a")         ## panels
const NAVY_LIGHT := Color("23307a")   ## buttons, unselected tabs
const BLUE_EDGE := Color("3a5bd9")    ## panel and field borders
const GOLD := Color("ffc21a")         ## primary accent
const GOLD_LIGHT := Color("ffe066")
const ORANGE := Color("ff5a1f")       ## pressed, primary actions, paint accent
const CYAN := Color("3fe0ff")         ## focus, section headings
const TEXT := Color("f2f4ff")
const TEXT_DIM := Color("a3add9")
const DISABLED_BG := Color("262c52")
const DISABLED_TEXT := Color("7c84aa")
const READY := Color("6df29a")        ## "Ready" and success text (always with a word, never colour alone)
const AWAY := Color("ffb347")         ## "Away" and attention text
## PBZ-131: combat feedback (hitmarkers, chain meter, announcements; GAME.md §14 proposes white body,
## gold headshot, red elimination). Every kind also differs in shape and words, never colour alone.
const HIT_BODY := Color("f2f4ff")
const HIT_HEAD := Color("ffc21a")
const HIT_KILL := Color("ff3348")
const HIT_RING_OUT := Color("ff5a1f")
const HIT_REMOVAL := Color("3fe0ff")
## Dim layer behind overlays (menus, settings, dialogs) at UIKit's strengths.
const SCRIM := Color("0d0f26")

## Menu backdrop sky, top to bottom (Main Menu.png: a bright sky above a cloud sea, darkened toward
## the bottom so panels and text stay readable).
const SKY_TOP := Color("2c7cf2")
const SKY_MID := Color("1b4cb3")
const SKY_BOTTOM := Color("0c1748")
## Paint colours for splashes and accents (the logo's splashes).
const PAINT: Array[Color] = [Color("ff2e88"), Color("ffc21a"), Color("3fe0ff"), Color("ff5a1f"), Color("6df29a")]
