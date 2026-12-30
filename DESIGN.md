---
# gstack: design-md-format=spec
name: BodegasNYC
description: Signage on the system shell. The map is the poster, the chrome is quiet native iOS, and the only loud things are green, orange and pink pins, a cyan breadcrumb trail and a heavy condensed title.
colors:
  primary: "#0A7A43"          # tint, "Deli Green"; dark #34C77B. Controls and bodega pins (the brand green, #154); never status or success
  on-primary: "#FFFFFF"       # dark #000000
  surface: "#FFFFFF"          # systemBackground; dark #000000
  surface-grouped: "#F2F2F7"  # secondarySystemBackground / grouped; dark #1C1C1E
  text: "#000000"             # label; dark #FFFFFF
  text-muted: "#636366"       # textMuted asset (#95 D6); dark #98989F, Increase Contrast #545458 / #AEAEB2. Data lines on opaque surfaces only
  text-secondary: "#8A8A8E"   # secondaryLabel flattened on white; dark #8D8D93. Symbols on material, system Form headers and footers (body text on material is .primary, #95 D11)
  text-tertiary: "#C4C4C6"    # tertiaryLabel flattened; dark #48484A. Non-text only (decorative chevrons), never on text (#95 D7)
  separator: "#C6C6C8"        # separator; dark #38383A
  accent: "#0A7A43"           # pin asset (#154); dark #34C77B. Bodega pins, cluster badges, the first-add legend and the placement crosshair. Deliberately the tint's values
  pin-glow: "#34C77B"         # pinGlow asset (#154 DS2), the same in both appearances. The green pin's glow only
  pin-glow-cat: "#FF9F0A"     # catPinGlow asset (#154 DS2), the same in both appearances. The cat pin's glow only
  accent-cat: "#FF9500"       # catPin, systemOrange asset color; dark #FF9F0A. Cat symbol everywhere, cat pins, the onboarding spine and the Streets Walked intro's symbol (#126)
  pin-glow-bathroom: "#FF375F" # bathroomPinGlow asset (#210), the same in both appearances. The bathroom pin's glow only
  accent-bathroom: "#FF2D55"  # bathroomPin, systemPink asset color; dark #FF375F. The bathroom pin and nothing else (#210)
  star: "#FFCC00"             # systemYellow; dark #FFD60A. Rating stars only
  walked: "#0891B2"           # walked asset (#154); dark #5AE3FF, Increase Contrast #066A85 / #A0F0FF. Walked trail and walked-history marks only (#170), New York City's palette
  walkedPacific: "#1D4ED8"    # walkedPacific asset (#251 DS1); dark #6EA8FF, Increase Contrast #1E3A8A / #A9CBFF. Los Angeles County's walked trail and every mark of a walk there
  walkedBay: "#1D4ED8"        # walkedBay asset (#252 DS1, owner amendment 2026-12-06): light the Pacific blue, dark #E3E7EC (pale iron), Increase Contrast #1E3A8A / #FFFFFF. The Bay Area's walked trail and every mark of a walk there
  driven: "#9A6700"           # driven asset (#251 DS1); dark #FFD60A, Increase Contrast #7A5200 / #FFE98A. The driven line in Los Angeles County and the Bay Area (#252 DS1: gold means driven in every region), the stripes' gold and the calendar's drive dash; never on a control
  error: "#FF3B30"            # systemRed as text only (form errors, destructive actions); dark #FF453A. The only red in the app (#154)
typography:
  display:
    fontFamily: SF Pro
    fontWeight: 800            # .heavy
    fontWidth: condensed       # Font.Width.condensed
    fontSize: 34pt             # .largeTitle text style; Dynamic Type scales it
    letterSpacing: 0
  display-detail:
    fontFamily: SF Pro
    fontWeight: 800
    fontWidth: condensed
    fontSize: 28pt             # .title text style
  headline:
    fontFamily: SF Pro
    fontWeight: 600
    fontSize: 17pt             # .headline
  body:
    fontFamily: SF Pro
    fontSize: 17pt             # .body
    lineHeight: 22pt
  subheadline:
    fontFamily: SF Pro
    fontSize: 15pt             # .subheadline; textMuted on opaque surfaces, .primary as body on material (#95 D11)
  label:
    fontFamily: SF Pro
    fontSize: 13pt             # .footnote; .caption 12pt and .caption2 11pt below it
    letterSpacing: 0
  mono:
    fontFamily: SF Pro
    fontFeature: tnum          # .monospacedDigit() on hours, counts, ratings
rounded:
  sm: 6pt                      # pin-label capsule padding radius equivalent; small insets
  md: 12pt                     # thumbnails, inset grouped rows, sheets' inner panels
  lg: 16pt                     # the floating map card
  full: 9999pt                 # pins, cluster badge, pin label, page dots, system buttons
spacing:
  xs: 4pt                      # title to body
  sm: 8pt                      # tight groups, card above the safe area, photo gaps
  md: 12pt                     # grouping inside a card or section, between buttons
  lg: 16pt                     # page inset, card inset and padding
  xl: 24pt                     # onboarding side inset, section change
  2xl: 32pt                    # major composition break
components:
  button-primary:
    style: borderedProminent
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.full}"
  button-secondary:
    style: bordered
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
  button-destructive:
    style: plain
    textColor: "{colors.error}"
  card:
    material: regularMaterial
    rounded: "{rounded.lg}"
    padding: "{spacing.lg}"
    inset: "{spacing.lg}"
    maxWidth: 480pt
    grabber: "36 x 5pt capsule, .secondary, centred, 6pt below the top edge, inside the padding; only on a card that can be flicked away, in a form that does not scroll (#313)"
  pin:
    size: 28pt
    backgroundColor: "{colors.accent}"
    backgroundColorCat: "{colors.accent-cat}"
    backgroundColorBathroom: "{colors.accent-bathroom}" # a bathroom and no cat; a cat wins (#210)
    symbolColor: "#FFFFFF on light green; #000000 on dark green, and on cat orange and bathroom pink in both appearances (#154 DS1, #210)"
    stroke: 2pt white
    shadow: radius 2, y 1
    glow: "blurred circles behind the pin: inner radius 7 at 95%, outer radius 20 at 60%, in {colors.pin-glow}, {colors.pin-glow-cat} or {colors.pin-glow-bathroom}; none under Increase Contrast (#154 DS3, DS7)"
    target: 44pt
  pin-selected:
    stroke: 3pt white
    shadow: radius 4, y 2
    glow: inner 10, outer 28
    scale: 1.15
  pin-label:
    font: "{typography.label}"   # .caption2, Dynamic Type capped at .xxLarge
    material: regularMaterial
    rounded: "{rounded.full}"
    maxWidth: 160pt              # text width before 6pt side padding; tail-truncated (#67)
    shadow: radius 2, y 1        # selected, held or dropping only; resting labels are flat
  cluster-badge:
    size: 28pt+
    backgroundColor: "{colors.accent}"
    textColor: "{components.pin.symbolColor}"   # no glow (#154 DS4)
  input:
    backgroundColor: "{colors.surface-grouped}"
    rounded: 10pt
  nav-link:
    textColor: "{colors.primary}"
  browse-toolbar:                # #160, #213: the map's top bar; no Map/List switch since #213
    order: "Filters (leading) | Your Walks (calendar), Settings (gearshape menu), Add"   # #213 PR 3; Locate Me moved to map-floating-buttons in PR 2
    voiceOverOrder: "Filters, Your Walks, Settings, Add"
    focusReturn: "a sheet opened from Your Walks or the gear (Sign In, Your Account, Import History) returns VoiceOver focus to that button when it closes"
    itemColor: label             # the glass default; no tint
    scrollEdgeEffect: "none; the map's top edge is clear at every width"   # met on iOS 26; on iOS 27 the band at the top of the map is MapKit's own edge effect, no public API removes it, re-check each 27.x seed (#166)
  map-controls:                  # #156 DS7; MapKit's own glass controls, nothing joins the toolbar
    controls: "MapCompass + MapPitchToggle (.mapControls)"
    placement: "MapKit's top-trailing corner inside the map, under the glass toolbar"
    compassVisibility: automatic # shows only when the heading is not north
    pitchToggleVisibility: "visible at a settled camera distance of 840 m (2 x blockZoomCameraDistance) or less and not while placing; else hidden"
    voiceOverOrder: "toolbar, floating buttons (top to bottom), map controls, bottom card, map content (#213)"
    label: "MapKit's own: \"2D mode\" while pitched, \"3D mode\" while level (ids ModeButton2D / ModeButton3D); the one string on the map outside AppCopy"
  map-floating-buttons:          # #213 PR 2, design DS1, DS2, DS8; MapFloatingButtonsLayout, StreetsWalkedButtonFace
    buttons: "Rewind (map.rewind, #220) above Streets Walked (map.streetsWalked) above Locate Me (map.locateMe), 12pt apart, trailing edges aligned"
    rewind: "clock.arrow.circlepath, .title3 medium, Rewind's alone; label \"Rewind\", hint \"Shows your blocks as of a past day.\", large-content viewer; only when the history's first day is before today (#220 DS2, DS4.9, DS4.10)"
    selected: "Rewind open: inverted label-colour glass (.glassEffect(.regular.tint(Color.primary).interactive())) with the symbol in systemBackground, trait isSelected, flipping 0.15s ease-out, instant under Reduce Motion; the rail's one tint exception, never Deli Green (#220 DS2)"
    form: "52pt Liquid Glass circle for a symbol face; the text face a fixed-width glass capsule 52pt tall, as wide as its widest strings (NYC over <0.1%)"
    material: "system Liquid Glass (.glassEffect(.regular.interactive())); label-coloured foreground, no tint, no custom shadow, no outer container"
    text: ".caption2 semibold scope label over .footnote semibold monospacedDigit percentage, 2pt apart, centred; capped at .xxLarge with the large-content viewer (cap exception 2)"
    scopeLabels: "MN, BK, QN, BX, SI, or NYC (none or several boroughs in view, and before the first settle); in Los Angeles County AV with Lancaster's number while the map's centre is on Lancaster's streets (#249 DS1: Antelope Valley), else LA with the county's (#251 DS3.3); in the Bay Area SF or CV while the map's centre is on San Francisco's or Castro Valley's streets, else BAY (#252 DS3), each the blocks walked or driven, counted once; VoiceOver, the large-content viewer and Your Blocks say Lancaster or Los Angeles County, San Francisco, Castro Valley or The Bay in full; outside every region, the last active region's label"
    streetsWalkedVoiceOver: "label Your Blocks (Streets Walked on the intro face; Your Streets in Los Angeles County and the Bay Area, #251 DS2, #252 DS2), hint \"Shows your block counts.\" in every region (the intro face keeps \"Explains how recording works.\"); value the full place, the percentage or counting, and Recording paused (\"Brooklyn, 3.2 percent\"); the large-content title the full place and state, never the short label (\"Brooklyn 3.2%\", \"Lancaster —\", \"Los Angeles County <0.1%\", \"New York City 3.2%, Recording paused\") (#249 DS4.6, #251 DS3.3)"
    placement: "16pt from the trailing safe area; on the card's baseline (24pt attribution clearance + 8pt) with no card or with a card beside them; 12pt above a card that covers their column"
    motion: "the bottom slot's 0.25s ease-in-out; opacity only under Reduce Motion; label and percentage cross-fade 0.15s ease-out, instant under Reduce Motion"
    hidden: "during placement and the whole first-add sequence, with their hit targets and accessibility elements; Rewind first for room, when the three-button stack would leave under 44pt below MapKit's controls (it stays open if it was; the card's close still closes it, #220 spec rule 2); Streets Walked also when under 44pt would remain below MapKit's top-trailing controls as they show (measured: 16pt below the safe top, 44pt each, 10pt apart; the compass only off north, the pitch toggle at 840 m or closer; so in phone landscape it hides only with both up), and when Streets Walked is unavailable; Locate Me last, when it cannot sit 12pt above the card and still clear the top bar (the safe area's top) and, by 12pt, MapKit's controls as they show (a tall card at the largest text sizes), back the moment the card goes or shrinks, by whatever means; a tall card with no close (\"Couldn't reach the map.\", which has only Retry) keeps the rail hidden while it is up: no button is ever over the card, under the toolbar or on MapKit's controls, and the card gives up no height for one (#299)"
---

# BodegasNYC

## Overview

**Creative North Star:** Signage on the system shell. A native iOS map app whose identity lives in
its data (green, orange and pink pins, seven amenities, a cyan trail) and its voice (dry New Yorker), not in its chrome.
The city goes quiet, the corner store lights up, and your walk is the trail of coins you collected (#154).
The chrome is quiet, translucent where it floats, and typeset in the system face; the one
typographic flourish is a heavy condensed title that reads like awning lettering.

**Product context:** Crowdsourced map of NYC bodegas. SwiftUI, Swift 6, iOS 26, MapKit `Map`,
Supabase. Users: NYC regulars on the sidewalk (primary), explorers (secondary), portfolio
reviewers judging native craft in the first minute (tertiary). Peers: Apple Maps, Google Maps,
Citymapper, Foursquare, Beli.

**The one thing to remember:** "It knows my block better than Apple Maps does, and it talks like
a New Yorker." Every decision below serves that: the data and the words carry the brand.

**Mode per surface:**
- Persuade: onboarding (3 pages). Quiet ground, heavy condensed title, orange symbol spine.
- Operate: map, filters (with search, #213), add flow, placement card. System controls in the
  tint; glass for controls, material for the one content card. The map is the only browse surface:
  #213 removed the List tab and its Map/List switch, so the top bar is
  `{components.browse-toolbar.order}` at every width and text size. Three glass buttons float at the
  map's bottom-trailing corner, Rewind, Streets Walked and Locate Me (`{components.map-floating-buttons}`,
  #213 PR 2, #220). Your Walks is one tap on the top bar's `calendar`; recording, the history file
  commands and the account live in the Settings (gear) menu (#213 PR 3). The map's top edge is clear at
  every width (`{components.browse-toolbar.scrollEdgeEffect}`). On iOS 26, the shipping OS, no scroll-edge band
  is drawn over the map. On iOS 27 the band at the top of the map (about 116 pt tall, roughly
  3 to 6% lighter than the map, ending in a hairline) is MapKit's own top-edge effect drawn inside the map, not the
  toolbar's scroll edge effect; no public API removes it (the only thing that hid it in the probe was
  hiding private subviews, which is not shippable and comes back after a camera move), so the app does
  not try to remove it. Re-check it on each iOS 27.x seed (#166).
- Read: bodega detail, reviews, photos. Opaque page, system sections, display register on the name.
- Experience: the first add and the milestone celebration (#280 DS2). The only two authored
  choreographies in the app; the second plays only when the user taps for it. The map medal that leads to it drops
  once and waits (#307).

**Reference sites:** none; competitive research declined 2026-10-20. Two independent proposals
(Codex, Claude subagent) were run against the same brief and synthesized here.

**Key characteristics:**
- The map is always on screen; everything else floats over it or slides over it.
- Every saturated color on the map is data: pin green, cat orange, bathroom pink (#210), star
  yellow, shared-walk violet (#177 DS1), and the walked region's palette (#251 DS1). A region carries
  its palette as it carries its voice: New York City's is the walked cyan alone; Los Angeles County's
  is the `walkedPacific` blue for walks and the `driven` gold for drives, a block walked and driven
  drawn as stripes (the gold line under the blue in dashes). The Bay Area's started as Iron and Gold (#252
  DS1, after San Francisco City FC) and was amended by the owner on real tiles: the `walkedBay` asset,
  Los Angeles's Pacific blue in light and pale iron at night, for walks, and the same `driven` gold for
  drives, stripes as in Los Angeles; gold means driven in every region.
  No region's palette changes another's marks, and a region never shows two palettes on its map. Red
  is errors only (#154).
- Violet is a walk someone sent you and nothing else. Where it ever shares a map with cyan, the
  two also differ in shape: yours breadcrumbs, theirs a solid line at every band. No violet
  controls, washes or badges. The one solid line of yours: Rewind's selected day's new blocks
  (#220 DS1), which never share a map with violet.
- One tint, Deli Green, for every control and every bodega pin: it means tappable, and it is
  the brand green. It never means status or success.
- System face everywhere; one display register (heavy, condensed) on five surfaces in the app
  (the milestone screen is the fifth, #280), and on three exported pictures: Share a Walk (#177 DS3), the
  recap frame (#221 DS1) and the milestone picture (#280).
- Copy is in voice (see `AppCopy`), one symbol per surface, the cat appears sparingly. On the map
  screen `figure.walk` is the floating Streets Walked button's alone, `calendar` is Your Walks in the
  top bar and `gearshape` is Settings (#213 DS3).

## Colors

**Strategy:** Restrained. Neutrals are the semantic system colors (`label`, `secondaryLabel`,
`systemBackground`, grouped backgrounds, `separator`), so dark mode is the system's own
hierarchy, not an inversion. One scoped exception (#95 D6): `secondaryLabel` flattens to 3.44:1
on white and 3.29:1 on grouped, under WCAG AA, so muted text on an opaque surface (for example
search result and duplicate rows, the detail header's address, distance and rating count, hours, review
dates, section empty states, the onboarding body, the root loading line, the add form's Closed
label, a tip inline in the form, the Filters sheet's Results lines) uses the
`textMuted` asset, #636366 / #98989F with Increase Contrast slots #545458 / #AEAEB2, at least
4.5:1 on white, grouped and the elevated #2C2C2E. Body text on material (#95 D11: every map
card body, tip messages on the card and in the popover, the sign-in and duplicate sheet bodies)
is `.primary`, as in iOS notification banners; titles keep `.headline` for hierarchy, and symbols
and icons on material stay `.secondary` (non-text, 3:1). Vibrant `.secondary` measured 3.3 to
4.0:1 on material in light, on `.regularMaterial` and `.thickMaterial` alike, so thickening could
not meet 4.5:1; the materials stay `.regularMaterial` and `.thickMaterial` is not used. System
`Form` headers and footers and the DEBUG captions keep `.secondary`. `.tertiary` is
never on text (#95 D7); it is for non-text decoration only (the duplicate chevron); inactive page dots, which must hold 3:1, are `.secondary` (3.44:1 light, 6.36:1 dark). Error and consequence copy is
`.primary` (#95 D8). Three asset-catalog colors, `pin` (Deli Green, the tint's own values, #154), `catPin`
(systemOrange) and `bathroomPin` (systemPink, #FF2D55 light and #FF375F dark, #210), are the data colors and the brand; stars are `systemYellow`; cluster badges are
`pin` green. The app tint (`AccentColor` asset) is Deli Green, #0A7A43 light and #34C77B dark.
Contrast: 5.4:1 on white, 9.6:1 on black. A walk someone sent you (#177 DS1) is the `sharedWalk`
asset, #7E22CE light and #CF8AFF dark, Increase Contrast #5A0FA3 / #DDB0FF (6.1:1 on light land,
7.1:1 on dark land, 4.7:1 on dark road grey, computed, not measured on tiles), drawn only as that
walk's trail.

**Light or dark:** both, decided by the system. The use scene is the sidewalk in daylight and the
corner at night; the map tiles already switch, so the chrome follows the system appearance.

**Rules:**
- Deli Green signals "tappable" in content: buttons, links, text actions, toggles-on, the
  selected tab. Icon and text buttons on Liquid Glass toolbars (filter, account, add,
  walked, `{components.browse-toolbar.itemColor}`; a sheet's
  Cancel) and the map's three floating glass buttons (Rewind, Streets Walked and Locate Me,
  `{components.map-floating-buttons}`) take the label color, which is the iOS 26 system behavior for glass;
  do not force the tint on them. One exception: Rewind while open is inverted label-colour glass, never
  Deli Green (#220 DS2). It is never used for a status ("open now", success, loading
  spinners). The `pin` asset carries the same green for bodega pins, cluster badges, the
  first-add legend symbol (an icon, not a control) and the placement crosshair (#154); it is a
  separate asset so a brighter daylight pin can diverge later without touching controls. The `AccentColor` asset carries it; toggles need an explicit
  `.tint(.accentColor)` on their `Section` because iOS switches ignore the asset, and there is no
  app-root tint because it would color every `ProgressView`. The user-location dot stays system
  blue (`.tint(.blue)` on the Map): it is status, not a control.
- Red is text only: form errors and destructive actions in sheets (#154). Nothing on the map is red.
- Orange is the cat and only the cat (cat pins, the cat symbol in the onboarding spine, the
  first-add card, the noBodegas empty state), and the Streets Walked intro's symbol (#126 D3). Yellow is stars and only stars,
  and the driven line in Los Angeles and the Bay Area (#251 DS1, #252 DS1: the `driven` gold, its stripes
  and the calendar's drive dash), and a finished freeway's medal with its rays and coins, which is driving
  (#280 DS2), and the trophy case's freeway markers and the driven streets in its place badges (#323 DS1, DS3).
  The gold never appears on a control.
- Pink is the bathroom pin and nothing else (#210): a bodega with a bathroom and no cat. A cat
  wins, so a bodega with both keeps the orange pin. The bathroom symbol elsewhere (filters, the
  detail data points, onboarding) is not pink.
- Cyan is the walked trail and the marks of walked history, Your Walks' day dots, its chart line
  and its per-day bars, Rewind's ruler dots and its selected day's new-block line, the Milestones
  record's tier dots, a walking milestone's medal with its rays and coins (on the map too, #307), the
  Neighborhoods screen's badges and borough maps (#297 DS15), the trophy case's place, distance and first badges
  and their dots (#323), and nothing else
  (#154, superseding #108 D1; widened by #170 D2, #188, #220, #280, #297 and #323): the
  `walked` asset, #0891B2 light and #5AE3FF dark, with Increase Contrast slots #066A85 / #A0F0FF.
  In Los Angeles County every one of those marks of a walk there takes the `walkedPacific` blue instead
  (#251 DS1): the trail, the calendar's dots, Rewind's ruler and new-block line, the Progress line and
  bars, the recap's frames and the shared picture (#6EA8FF, the asset's dark value, on those always-dark
  images). In the Bay Area the same marks take the `walkedBay` asset (#252 DS1 as amended 2026-12-06:
  #1D4ED8 light, the Pacific blue; #E3E7EC dark, pale iron; Increase Contrast #1E3A8A / #FFFFFF with no
  track) and the always-dark pictures draw a Bay Area walk in #E3E7EC (DS1.2). In light the Bay Area's
  walks are Los Angeles's blue: on real light tiles iron's solid line at far zoom read as a map road
  carrying the street's lettering (DS1.3 as amended). At night pale iron stays close to the map's light
  lettering and to `.primary` text: on the map the walked mark keeps its form (8pt dots on a 35%
  track), which no map feature has; on the calendar, the bars and the Progress chart the walked marks
  read as plain ink at night, accepted with the palette. `walkedBay` is the Bay Area's walked marks
  only (DS1.4). A drive there is a solid `driven` gold line, 4pt and 3pt at the breadcrumb bands and the
  walked widths at the line bands, freeways included, under the walked trail; a block walked and driven
  is stripes at the walked width: the gold line with the blue over it in dashes, flat ends, at every
  band. The code passes a dash and a gap of twice the line's width each (the design review's value);
  MapKit draws them at about four to five times the width, and the owner kept that look (2026-12-06). Increase Contrast resolves both assets to their contrast slots
  and draws no track. The calendar marks a driven day with a 10 x 3pt gold dash after the dot's slot.
  A mark is never a wash: no fill under the chart line (#170 DS6), and a dot is never the only
  signal (the day's number is `.primary` when walked, DS8.1). A bar's lighter part (blocks walked
  before, the same cyan at 35%, the breadcrumb track's tone) is always closed by a 1pt outline in the
  solid cyan, so no tint stands without a solid mark; Increase Contrast draws that outline in the
  contrast slot with no tint (#188).
  At the 8 and 5pt bands the trail is breadcrumbs: round dots (zero-length dashes with round caps)
  over a translucent track of the same cyan at 35%: 8pt dots every 16pt on a 16pt track, and
  6.5pt dots every 13pt on a 14pt track. At the 3 and 2pt bands it is a plain solid line with no
  track. The trail cools as you leave your block: the switch from breadcrumbs to the solid line
  is one settle at the 2 km edge (2,200 m on the way out). Every track is drawn before any dots,
  so a track never covers another run's dots at a crossing. While breadcrumbs draw, the layer
  hides past 500 visible runs (two polylines a run), and past 1,000 for the line. Increase
  Contrast draws dots or line in the contrast slots with no track (#154 DS7). While Rewind is open
  (#220 DS1) the selected day's new blocks are drawn over the rest, distinguished by shape, never by a
  second tone: at the breadcrumb bands a solid line at the dot width (8 and 6.5pt) over the same 35%
  track, at the line bands a solid line at double the width (6 and 4pt); Increase Contrast keeps the
  widths with no track. Today shows it too, so opening Rewind on a day with new blocks changes the
  map: that change is the mode cue. Full opacity
  with round caps and joins. Each walked block is a line on its street's centerline, chained into runs, drawn above
  the roads and under the labels, pins and location dot (`.mapOverlayLevel(level: .aboveRoads)`),
  8pt up to 400 m of visible height, 5pt to 2 km, 3pt to 8 km, 2pt above, with 10% hysteresis on
  the way out. Visible height is the app's measure, not the screen's: the ground distance from
  the top-centre to the bottom-centre of the Map's laid-out frame (`visibleHeightMeters`). On the
  iPhone 17 Pro simulator (iOS 26.5, #113 QA) that measured about 0.75 of the full screen's
  height; the ratio varies with device and safe areas. There, an 850 m level camera
  measures about 350 m while about 480 m of street is on a full screen, so the bands are roughly
  530 m / 2.6 km / 10.5 km of full-screen height on that device. Pitched, the bands read the level
  equivalent (#156 spec D3, as for the pin labels), so a tilt at block zoom keeps the 8pt
  breadcrumbs; the culling keeps MapKit's own region, so every run in view draws up to the far
  field and the run caps below stay the one valve (#156 eng D3; a far-field clamp is TODOS). Past 1,000 visible runs (2,000 in the spec, lowered after the R3 device check) the layer hides and the bottom card says "Zoom in to see
  your blocks."; it never draws a subset. Changes land at camera rest and swap in place, with no
  fade: MapKit does not animate `MapPolyline` changes (#113 dropped D10's 0.2s fade), so Reduce
  Motion needs nothing special. Nothing is written mid-gesture, and a settle that changes nothing
  drawn writes nothing. A history at or under the band's run cap (500 runs while breadcrumbs draw,
  1,000 for the line) is drawn whole, whatever the view, so a pan settle changes nothing drawn
  and writes nothing (#119); only a larger history is culled to the view, where a run is drawn
  while its box meets the view plus 25% on each side and the caps count the runs in view. A
  history between 501 and 1,000 runs is therefore whole as a line and culled as breadcrumbs. A
  wider retain margin (#115) was reverted: on device it did not cut settle hitches, because MapKit's
  add/remove cost grows with the lines drawn, not only the lines changed (#113).
- The three pins are distinguished by glyph (`cat`, `toilet`, `figure.wave`) as well as color,
  so green, orange and pink are a redundant encoding, not the only one (#210); the glyph also takes the
  fill's on-colour (#154 DS1). Keep it that way.
- Materials (`.regularMaterial`) carry floating content (map card, pin label); `.thickMaterial` is not used (#95 D11). On iOS 26 the
  system's Liquid Glass carries floating controls (toolbars, tab bar, map buttons) by default;
  do not apply glass to content and do not apply material to controls. Pages are opaque.

## Typography

**Face:** SF Pro, the system font, in every role. Deliberate, not default: the app is used
one-handed on a sidewalk, must scale through the accessibility Dynamic Type sizes, sits next to
MapKit's own labels, and should move like Apple built it. A bundled face would cost metrics
plumbing and read as a web app. There is no font to load.

**Display register (D5, 2026-10-20):** weight `.heavy`, width `.condensed` (`Font.Width`), on
exactly five surfaces: onboarding page titles (`.largeTitle`), the first-add card title
(`.headline`), the bodega name in the detail header (`.title`), the Streets Walked intro
headline (`.largeTitle`, #126 D4), and the milestone screen's name (`.largeTitle`, #280), the seventh surface
counting the two exported ones below. In SwiftUI:
`.font(.display(.largeTitle))`. The register lives only in `Font.display(_:)`
(`BodegasNYC/Views/Font+Display.swift`); never write the width chain inline. This amends DD1's
`.largeTitle.bold()`. Condensed, not compressed: compressed heavy degrades at accessibility
sizes. The register never appears in body text, list rows, the map card body, or labels.
Exception, for the exported Share a Walk picture only (#177 DS3): its block count ("38 blocks")
is a fifth display-register surface, drawn by `SharedWalkCard` in UIKit (SF Pro heavy, condensed
width, 34 pt, tabular digits), since a rendered image cannot use `Font.display`. A second
exception, for exported media only (#221 DS1): the monthly recap frame's running count ("212 new
blocks") is a sixth surface, drawn by `WalkRecapRenderer` with the picture's font. The milestone
belongs to one surface wherever it is drawn (#280): the medal's number and lights on's counter are lettering in
a drawing, sized to it by `Font.displayArt(size:weight:)` and hidden from VoiceOver, which hears the name
instead; the milestone picture sets its name in the same register at 34 pt (`MilestonePicture`). `displayArt`
is for those only.

**Scale:** Dynamic Type text styles only, never fixed point sizes except for symbol sizes
(44pt onboarding spine, 28pt card symbol column, 14pt pin glyph) and the pin label, which is
capped at `.xxLarge` (DD16, kept by #67 design D5): past that the capsule outgrows the 28pt
circle it names and block-zoom placement would hide most labels. The tradeoff is deliberate: the
Filters sheet's search result rows, which wrap at every size and carry the distance, are the fully
scaling way to find and compare places (the List tab was until #213; the owner accepted losing a
full browsable list on 2026-11-30). The second cap exception is the map's floating Streets Walked
button (#213 design DS1): its scope label and percentage scale to `.xxLarge` and stop, because the
52pt glass capsule cannot grow without covering the map's corner; it and Locate Me show the system
large-content viewer past the cap, and Your Blocks, one tap away, carries the same numbers at every
size. The third cap exception is Rewind's ruler labels (#220 DS4.7): `.caption2` capped at
`.xxLarge`, because the 58pt ruler keeps its height at every size; the card's date and count above
it scale fully and VoiceOver reads the day in full. Another exception is the exported Share a Walk picture (#177 DS2):
its type is fixed (34 pt count, 17 pt lines, nothing under 17 pt because the image lands near
12 pt in a message thread) and ignores the sender's Dynamic Type, appearance and Increase
Contrast, because it is made for other people; the form around it scales fully. The recap frame's
type is fixed the same way (#221 DS7); the Recap tab draws none of it, so nothing in the tab ignores
Dynamic Type. Hierarchy comes
from the text style and color, not from weight alone:
title `.headline`, body `.subheadline` `.primary` on cards (#95 D11); `.subheadline` + `.footnote`, both
`textMuted`, on section empty states; `.title3` `textMuted` for onboarding body. No text is
`.tertiary` (#95 D7).

**Numerals:** `.monospacedDigit()` on hours, counts, the rating number and a result row's distance
value so columns do not jitter (not on the detail header's distance sentence: it is prose).

**Copy:** every string comes from `AppCopy` and passes `AppCopyVoiceTests`. Titles and bodies
are sentences; labels are Title Case; values (`CopyString.Kind.value`, #68) are short data
fragments in a data position, 1 to 4 words, no period, not Title Case, never starting lowercase
("2 blocks", "Around the corner", "0.6 miles"). Symbols are exempt from the voice test.

**Copy follows the region's voice** (#251 design DS2, PR D): New York City's strings never change
by a character; in Los Angeles County the feature is "Your Streets", the calendar "Walks and Drives",
freeways "the 405", and a string driving would make untrue says walks and drives
(`AppCopy.SoCal`, read through `AppCopy.voiced`). The Bay Area reads Los Angeles County's strings except
where #252 DS2 chose its own (`AppCopy+Bay.swift`): the region is "The Bay", freeways are bare numbers
("280"), and the empty state is "Walk or drive somewhere. Hella blocks to go." Besides PR C's names and lines: the recorder card's
"Your Streets needs location set to Always. Your blocks stay.", the calendar's footer "A block counts
once a day. Miles count walking and driving on streets and freeways, repeats included. Days start at
4 a.m.", its estimate line "Some days are estimates. Rides may count as walks.", the failure lines
ending "Your history is still saved." (as the off-street line, DS3.7), "Finding walks and drives…",
the day map's "Map of this day.", Import from "Adds walks and drives from a file." through "Your
walks and drives are in." and "Your Streets isn't available right now.", and the menu hints. Walks-only
surfaces (Rewind, Recap, Share a Walk, Progress and the bars) keep the walking words and say so. The
permission purpose strings are one per app, so they are written true for every region; the Bay Area
needed no change to them (#252).

**Distance units follow the region of the fix** (#249 AC 14, DS4.5): blocks only when the location fix
is in New York City; with the fix anywhere else (Los Angeles County, the Bay Area, or outside every
region), "Around the corner" under the
same rule, otherwise miles in the same format ("0.2 miles"), and "Under 0.1 miles" ("Under 0.1 miles
from you." in VoiceOver and the detail header) for a distance that rounds to "0 miles" without earning
the corner. Never the map's region and never the pin's.

## Layout

**Grid:** 4pt base. Page inset 16pt; card inset 16pt and padding 16pt; onboarding inset 24pt.
Grouping 12pt, title-to-body 4pt, section change 20 to 24pt, major break 32pt. Leading alignment
everywhere, except a trailing data value on a result row, which sits at the row's trailing edge when
the whole row fits on one line, and the Results section's loading spinner. Nothing else is centered
except the page dots, the photo viewer counter (#107), a viewer page's content (the
photo, or its load failure standing in its place), and the Your Walks calendar grid (#170 DS3): seven
equal columns edge to edge with no page inset (45.7pt each on an iPhone SE), each day's number and
dot centred in its column; its month headers, footers and the accessibility-size list stay leading
at the 16pt inset.

**Widths:** floating overlays `maxWidth: 480pt` centered (iPad, landscape); onboarding content
`maxWidth: 560pt`, top-aligned at 25% of the height.

**Density:** medium on the map (one floating object at a time in the bottom slot; precedence
placement card > Rewind card (#220) > first-add card > recorder problem > loadFailed (#307 D5, so Retry never waits) >
milestone (#280 DS6; a medal, not a card, #307) > the other empty states (noneNearby or
noneOnBlock, noBodegas, noFilterMatches, noSearchMatches) > add tip > streets banner > month-end recap card (#221) > zoom in for
blocks, #123 DS2, #213), comfortable on
onboarding and detail. The floating buttons at the bottom-trailing corner are controls, not a
second slot occupant: they sit beside the card when the width leaves their column free and 12pt
above it otherwise, and never cover it (`{components.map-floating-buttons.placement}`, #213 DS8). At block zoom the pin layer carries names (#67); the bottom-slot rule is
unchanged. The map is never replaced by a results screen: search results are rows in the Filters
sheet, and a row flies the map to its pin (#213); detail zooms out of its pin.

**Touch:** 44pt minimum for every target, including the pin's hit area and a card's close; a card that is flicked away is its own target (#313).

## Elevation & Depth

Three layers: the map (opaque), floating content on `.regularMaterial`, floating controls on
system Liquid Glass. Shadows are offset and soft: `radius 2, y 1` on pins and cluster badges,
`radius 4, y 2` on the selected pin, `radius 10, y 4` at 35% on the map's milestone medal (#307). The card relies on material contrast plus the same small
shadow. Pin labels at rest are a flat material layer; the selected, held or dropping label
carries the small shadow (#67). No zero-offset glows except the two data glows, the pin glow and
the trail's track (#154); no borders as depth. Sheets use system presentation;
the sign-in sheet from the add flow is `.medium` detent on `.regularMaterial`.

## Shapes

Radius hierarchy: 16pt for the floating card; 12pt for photo thumbnails and inset panels;
capsule for pins, cluster badges, pin labels, page dots, and system buttons (iOS 26 default
shape; do not override it). Nested radius = outer radius minus the gap. No pills as labels; a
capsule is a control or a pin label, never a tag.

## Components

**Map bottom card** (`MapBottomCard`, DD13): 16pt inset, `.regularMaterial` in a 16pt rounded
rectangle with the small card shadow (radius 2, y 1, under the shape), 16pt padding, 8pt above
the safe area, max 480pt. Grid: 28pt symbol column
(`.title2`; `.catPin` for cat, `.secondary` otherwise), title `.headline`, body `.subheadline`
`.primary` (#95 D11; `.lineLimit(4)`, `.minimumScaleFactor(0.85)`), `.bordered` action row below the text. Stacks
vertically at `.accessibility1` and up.
Leaving (#313): a control that ends a mode is a labelled close (Rewind). A message that fits is flicked down
and away, and shows a grabber. A message that has to scroll keeps a visible Dismiss. The messages are the recorder
card, the add tip, the streets banner and the recap card (`MapBottomCard.Content.swipesAway`); every other card has
no grabber and does not move under a drag. The grabber is `{components.card.grabber}`: the quietest thing on the card,
in `.secondary` because it is the only sign that the card moves, the same size at every text size, hidden from VoiceOver;
no card grows for it. The whole card is the drag target, its buttons included: a drag that starts on one never
performs it. The flick is the milestone medal's, one rule (`BottomSlotFlick`, under Motion).
A card keeps its layout while everything the eye sees of it
can be on screen, which includes the margin behind the top bar. A card that is flicked away is never taller than the
room under the bar: when it would be, even without its symbol, it scrolls and shows Dismiss (#313 DS11). Past that room
(accessibility sizes, mostly in landscape)
decoration goes first: a leading symbol on a row of its own is left out, so it never pushes a control below the fold.
Only a card still too tall scrolls, inside its own shape under the top bar, title first and the action at the end, its
scroll indicator flashing once (#291); there a drag scrolls, so a message has a trailing `xmark.circle.fill` close in
`.secondary` with a 44pt target ("Dismiss"), clear of the top bar, beside the symbol, which then stays, and no grabber.
The rule is the shared chrome's. The placement card, whose buttons are the task, and the Rewind card,
whose reserved second lines give way when room is short, fit without scrolling on every supported phone
at AX5 landscape. Reading order title, body, action, then the close where there is one. VoiceOver: a message
has a Dismiss action in the forms without the close, and the escape gesture in every form; when either leaves the slot
empty, focus goes to the Streets Walked button, else the gear, and with another card there it is left to land on that.
Every content change moves from the bottom edge
with opacity over 0.25s ease-in-out (opacity only under Reduce Motion, #23). States: emptyState (noBodegas cat/catPin with bounded
breathe; noneNearby `mappin.slash`; noneOnBlock `mappin.slash`, the nearby empty card at block zoom,
"Nothing on this block yet." / "Pinch out and look around. Or add the one on your corner." with
Add a Bodega (#84; above block zoom noneNearby keeps "Nothing near you yet."); noFilterMatches
`line.3.horizontal.decrease.circle`, "Nothing with all of that." with Clear Filters, while a Must Have
switch (with or without a search) hides every loaded pin; noSearchMatches `magnifyingglass` (#213), a
search alone that hides every loaded pin and matches nothing in the whole city either, so a match
outside the loaded area never shows it: "Nothing called “<query>.”" / "Try the cross street." with a
`.bordered` Clear Search that drops the text and keeps the switches; loadFailed
`exclamationmark.triangle` (#213 eng R3), the map's fetch failed: "Couldn't reach the map." / "Try
again in a second." with a `.bordered` Retry, and it cannot be sent away, since that would remove the only
recovery), firstAdd, addTip, streets banner ("No streets yet." once a count finds no walked
blocks, never while the first count runs and never while recording is paused, #108 D8, #123 DS3),
zoomInForBlocks (`plus.magnifyingglass`, title only, lowest precedence, #108 D3), recorder (#123 DS1, DS6:
Streets Walked's recorder problem, under first-add and over everything else; `.secondary` symbol, `.bordered`
Open Settings when Settings can fix it; it can always be sent away). Recorder problems, one shown in the order restricted >
denied > servicesOff > preciseOff > needsAlways > saveFailed: needsAlways `location.slash` "Recording paused." /
"Streets Walked needs location set to Always. Your blocks stay."; denied `location.slash` "Recording can't see
you." / "Location is off for this app. Your blocks stay."; servicesOff `location.slash` "Recording can't see
you." / "Location Services is off for the whole phone."; restricted `location.slash` "Recording isn't allowed
here." / "Location is restricted on this phone. Your blocks stay." (no action); preciseOff `scope` "Recording
paused." / "Blocks need Precise Location, and it's off."; saveFailed `exclamationmark.triangle` "That stretch
didn't save." / "Recording keeps going. Your other blocks are fine." (no action; recording continues). Sending
the card away hides it for that problem until the problem changes or the next cold launch, in every window; the
Settings menu and Your Blocks still say paused. VoiceOver hears the card's title when a problem appears while the app is
active, and "Recording again." when recording resumes. There is no tracking-error banner.

**Pin** (`BodegaPinView`, DD3, `PinCircle` since #154): 28pt circle, `.pin`, `.catPin` or `.bathroomPin`
(`PinKind`, #210: cat first, then bathroom, then the default), a 14pt
glyph in the fill's on-colour (white on the light green #0A7A43, 5.4:1; black on the night green
#34C77B, 9.6:1; black on the cat orange in both appearances, 9.6 and 10.2:1; #154 DS1; black on the
bathroom pink in both, 5.8:1 on #FF2D55, where white is 3.6:1, #210), 2pt white
stroke, shadow 2/1 cast by the circle alone, 44pt hit area, anchored at center. Behind it a glow:
two blurred circles in `pinGlow` (#34C77B), `catPinGlow` (#FF9F0A) or `bathroomPinGlow` (#FF375F), the bright value in both
appearances, inner radius 7 at 95% and outer 20 at 60%; selected 10 and 28 (DS2, DS3). The glow
scales with the selection and rides its 0.15s ease; it is not a label obstacle (the circle's
32pt is). Increase Contrast: no glow, only fill, glyph, stroke and the black shadow (DS7);
Reduce Transparency changes nothing. Selected: 3pt stroke, shadow 4/2, scale
1.15, drawn last. Label: `.caption2` `.primary` on a `.regularMaterial` capsule, one line up to
160pt of text, tail-truncated, 4pt above the circle. It shows when the pin is selected (held) or
dropping, and at block zoom on every pin whose label clears every kept label and every drawn
circle (#67). Block zoom is a visible map height (top-centre to bottom-centre of the map) of
400 m or less; labels stay until it passes 440 m, so a settle near the line never blinks them.
That height is the app's `visibleHeightMeters`, the Map's laid-out frame, not the full screen.
On the iPhone 17 Pro simulator (iOS 26.5, #113 QA) it measured about 0.75 of the full screen's
height (the ratio varies with device and safe areas): an 850 m level camera measures about
350 m with about 480 m of street on a full screen, so 400 / 440 m are roughly 530 / 590 m of
full-screen height on that device. Pitched, the height is the level equivalent (#156 spec D3):
the camera distance times the height-to-distance ratio the last level settle measured at this
map height (0.412 on that simulator), so a hand tilt or the pitched landing keeps block zoom and
its labels; no threshold moved. A pitched settle with no ratio for this map height (a rotation
while pitched) uses the raw measure, which up the street is past 440 m or off the ground, so the
labels drop until the pitch toggle levels the map or the next level settle calibrates. The label
pan guarantee below holds for uniform screen translations; a pan while pitched is not one, so it
may swap which neighbour is named. Pins over buildings (#156 DS1): at the pitched landing the
destination pin, its capsule and the next street name read first in light, dark and Increase
Contrast over low-rise and tall blocks, label text at 4.5:1 or better against the composited
building faces; if not, the ladder is an opaque `systemBackground` capsule, then 45° instead of
55°, then `.flat`; never a stronger glow.
Placement: held and dropping labels first, always kept; then north to south, then by id; a label
that would touch another label (4pt clearance) or another pin's, cluster's or the location
dot's drawn circle is hidden, never moved. The location dot counts as drawn, a 24pt square for
the blue dot and its white ring; its translucent accuracy halo may be covered, so a user standing
on a bodega keeps its name. North-first is for pan stability, not relevance: a
pure pan never swaps which neighbour is named, so do not change it to distance from the centre.
Labels change only when the camera settles (or the map's size or the text size changes); a pinch clears them and the settle brings them back; each fades 0.2s ease-out, opacity
only. During the first add only the dropping pin is labelled. A hidden label is recovered by the
tap, which holds the pin 0.25s and commits to detail. A tap on a shown label opens its pin
(MapKit hit-tests the whole annotation view, label included); where a label lies over a
neighbour's 44pt target, a tap there still opens the neighbour (checked live on #67). Labels under the glass toolbar or the bottom
card are illegible, as pins there already are. Drop: spring 0.5s bounce 0.35 with success haptic; Reduce Motion:
0.2s fade in place. VoiceOver: name, "Has a cat" (or "Has a Bathroom" on the pink pin, #210; a cat pin reads only the cat), button trait.

**Rewind card** (`RewindCard`, `RewindRuler`, #220 DS3, DS4): the bottom slot's occupant while
Rewind is open, under placement and over every other card. `{components.card}`'s material, radius
and shadow with no symbol column (a written departure from DD13): 16pt top, 12pt bottom, the text
16pt from the leading edge, the close top-trailing (44pt, "Close Rewind"). Two text lines at one
reserved height, so nothing the card shows changes it: the date `.headline` ("Fri, Nov 20", ", 2025"
in another year, "Today, Nov 30" on today), one line scaling to 0.85 below `.accessibility1` and
two lines reserved from it (an amendment to DS4.3, 2026-12-01: one line cut the date at AX5), then 4pt, the count
`.subheadline` `.primary` monospaced digits ("1,204 blocks · 9 new", "1 block", the new part left
out at zero, " · estimate" on an estimated day; over the run cap "Zoom in to see your blocks." in the
same slot), one line reserved below `.accessibility1` and two from it. 8pt, then the ruler row edge
to edge: a 44pt Deli Green `chevron.left` and `chevron.right` (system disabled look at the ends,
holding repeats) either side of the 58pt ruler, 22pt per day: ticks 1pt `.secondary`, 18pt on a
walked day under a 6pt `walked` dot and 10pt otherwise; a 2 x 24pt `.primary` needle fixed at the
centre; `.caption2` `.primary` labels ("Today" on the last tick, the month on the 1st and the first
tick, the year on January 1st, the 8th, 15th and 22nd; a label within two ticks of a higher-ranked
one dropped); an edge fade on both sides, none under Increase Contrast, where the ticks are
`.primary`. Dragging moves a day per 22pt and snaps on release; both ends clamp with no rubber band
and no momentum; tapping "Today" jumps to today. No haptic, no play button, nothing remembered
between opens; it opens on today, survives backgrounding and is closed on a cold launch. Pins, pin
labels and the stand-in leave the map while it is open, with no fade; the location dot stays and
the Streets Walked button keeps today's live percentage. The X, the Rewind button again, starting
placement and Clear History close it; sheets leave it open. VoiceOver: date, count and ruler are one
adjustable element, "Day", valued like "Friday, November 20, 1,204 blocks, 9 new, estimate" ("today"
after today's date), stepping a day; the chevrons are hidden (the adjustable action covers them);
focus goes to it on open and back to the Rewind button on close. The camera is never written.

**Month-end recap card** (`RecapOfferCard`, #221 PR 3, eng E12, E13, design D3, D4, D6, DS6): the
bottom slot's offer of the month that just ended, under the streets banner and over "Zoom in to see
your blocks.", and held back while placing, while the first add's sequence runs (from the submit to
its card's dismissal, not only while that card is up) and while Rewind is open. The standard
`TextSlotCard` on the DD13 grid: `play.rectangle` in `.secondary` in the 28pt symbol column, never
cyan or the tint; title `.headline` "October is in."; body `.subheadline` `.primary` with the month's
real numbers, "22 days walked, 312 new blocks. Watch the month fill in." ("1 day walked, 1 new
block."); a `.bordered` Play Recap. Reading order title, body, action. The
slot's own 0.25s motion, opacity only under Reduce Motion; not announced when it appears. Offered
only for the last finished month (the 4 a.m. New York walk day) and only when that month has a new
block; judged when the walk history lands and when the app comes forward, with one fresh history
read first when a month has ended since the last read. Lifetime: it returns on later opens until
Play Recap, a flick down (its close did the same before #313; the month stays in Your Walks, Recap), or opening
the Recap tab at that month yourself; after any of those it never
returns, and the next month's end replaces it. The one stored value is the retired month, a
`yyyy-MM` string, written before anything else. Play Recap opens Your Walks on Recap at that month
and plays it from the start once its picture is ready, once (`recap_played` with `from_card`); under
VoiceOver it opens on the totals with focus on "Day" instead; a failed picture, a month change or
leaving the tab drops the intent, and Retry lands paused. Closing that sheet returns VoiceOver focus
to the top bar's Your Walks button.

**Placement card** (`PlacementBottomBar`, #23): the bottom slot's top-precedence occupant, in the
card family. Chrome `{components.card}`: `.regularMaterial` in a `{rounded.lg}` 16pt rounded
rectangle, `{spacing.lg}` 16pt padding and side inset, `maxWidth` 480pt, `{spacing.sm}` 8pt above
the slot's 24pt attribution clearance, the card shadow. Text column: a title
`.headline` in voice (`AppCopy.placementCardTitle`), no body, no symbol column. Action row below:
Near Me and Cancel `{components.button-secondary}`, Use This Location
`{components.button-primary}`, on one row only while all three fit without wrapping (on a
402pt-wide iPhone they do not, so it stacks there too); stacked: Near Me and Cancel on one row
while they fit, Use This Location full width below; always stacked from `.xLarge` up. In
landscape at accessibility sizes the title keeps to one line (scale factor down to 0.5) so the
crosshair still fits above the card. Near Me lands at block zoom and does not follow; a second
tap re-centres (#84 design D7). It is a task panel: the material groups the task
and its buttons keep native control styling. This is the one material-under-controls exception
to the Colors rule. The placement tip is a popover on Use This Location, arrow at the bottom,
presented 0.3s after the card appears and dismissed before the card leaves. The crosshair
is the pin's own chrome at rest (#154 DS10): a 28pt `pin` green circle, white stroke, `figure.wave`
in the DS1 glyph colour and the rest glow, a preview of exactly the pin that drops; it does not
scale with text. It is centred in the band the card leaves uncovered and is
hidden from VoiceOver; the card's title is the instruction.

**Cluster badge:** same family as the pin, `pin` green fill, the count in the pin glyph's colour,
same stroke and shadow, no glow (#154 DS4). Never labelled.

**Map tiles** (#67 design D1, #154, #156): `.standard(emphasis: .muted)` on both maps,
following the system appearance (no view forces a colour scheme on a `Map`; the muted map at night
is the night look). Elevation (`POIFilter.mapStyle(elevation:)`): `.realistic` on the browse map
(`BodegaMapViewModel.browseMapElevation`), whose 3D buildings MapKit draws only when the camera is
pitched, so every level view looks as it did flat; `.flat` on the detail preview (#150 R1's
memory gate). The fallback for the device A/B (#156 AC 12) or a trail the buildings hide (AC 13)
is one constant: `browseMapElevation = .flat`, pitch kept. Measured on the simulator (iOS 26,
2026-11-07), MapKit extrudes buildings at a pitched camera under `.flat` too (a hand tilt on
main showed them), so `.flat` changes the tiles' rendering detail, not whether buildings stand
in front of the trail. At a pitched camera the **near field**
is the level-equivalent box around the camera (the settled frame's data region, below): pins
there are clustered on the block grid and are the only label candidates (#156 DS2). The **far
field** is the rest of what MapKit shows up the street: its pins keep their size and glow, never
labelled, no second clustering pass (DS3). In `.nearby` a pitched settle fetches out to MapKit's
own north edge, clamped 200 m to 1 km (DS4), so the streets in view have their bodegas. Above block zoom Apple's commercial points of interest are excluded
(`POIFilter.commercialHidden`), so the map's only business names are ours: store, food market, restaurant, cafe,
bakery, brewery, winery, nightlife, pharmacy, laundry, ATM, bank, gas station, EV charger, car
rental, hotel, fitness center, movie theater, theater, marina, spa, beauty, automotive repair,
music venue (`BodegaMapViewModel.excludedPOICategories`). Businesses Apple leaves unclassified
still show there; no exclusion can hide them. At block zoom (the labels' 400 / 440 m line) and on
the detail preview the filter is an include list of wayfinding only (`POIFilter.wayfindingOnly`,
#154 DS8), which also drops the unclassified badges, so the badges leave in the same settle that
brings our labels in. Wayfinding stays at every zoom: public transport, parks,
schools, universities, hospitals, libraries, museums, landmarks, airports, stadiums, national
parks, beaches, zoos, aquariums, amusement parks, fire stations, police, post offices, restrooms.
Pin labels are placed clear of the location dot itself (24pt) at each settle; the dot may drift
under a label between settles, and its accuracy halo may sit under a label.

**Map controls** (#156 DS7, `{components.map-controls}`): MapKit's compass and pitch toggle,
declared with `.mapControls` and drawn by MapKit in its top-trailing corner inside the map, under
the glass toolbar; nothing joins the toolbar (#160). The compass keeps MapKit's rule (only when
the heading is not north). The pitch toggle is the way back from the tilt and the explicit 3D
action: shown at a settled camera distance of 840 m or less (twice the landing's) and never while
placing (a pitch there would slide the crosshair's ground point), hidden otherwise, so a wide view
is never pitched by it. VoiceOver reads the toolbar, then the floating buttons top to bottom, then
the bottom card (title, body, action, then a close where it has one), then the map, with MapKit's controls read first inside
it (they are part of MapKit's own element tree, so they cannot sit between the buttons and the
card), then the map's content (#213 design review); the toggle's label is MapKit's, the one string on the map outside `AppCopy`. Rotating to
landscape while pitched may drop the labels (the level ratio is per map height); the toggle or
the next level landing brings them back (DS8).

**Onboarding page** (`OnboardingView`, DD1 + D5): opaque `systemBackground`; 44pt symbol in
`.catPin` (`cat`, `line.3.horizontal.decrease.circle`, `mappin.and.ellipse`); title in the
display register; body `.title3` `textMuted` (#95 D8); `VStack(spacing: 12)`; buttons pinned in a bottom
`safeAreaInset`, full width, `.controlSize(.large)`, primary `.borderedProminent`, secondary
`.bordered`, 12pt apart; three custom 8pt dots (`.secondary`, 3:1 non-text with a clear step from the current `.primary` dot; #95 D7); Skip
top-trailing `.body`, pages 1 and 2. Page 3 buttons show a `ProgressView` while the root is
loading. Advance 0.3s ease-in-out; exit 0.35s (0.25s opacity-only under Reduce Motion).

**Detail header:** name in the display register (`.title`, heavy, condensed), address
`.subheadline` `textMuted`, stars `systemYellow` with the numeric rating tabular and the review
count `.subheadline` `textMuted` (#95 D6). `RatingSummaryView`
renders nothing when there is no average; the reviews section owns the empty state. Third line
(#68): the distance as a sentence, `AppCopy.distanceFromYou` ("2 blocks from you."),
`.subheadline` `textMuted`, no monospaced digits, 4pt under the address (under the name when there
is no address); its own VoiceOver element, not a header. While location is authorized with full accuracy the line is
reserved as an empty line and the sentence fades in over it (0.2s `easeOut`, opacity only), so
the sections below never shift. A load failure under the sections is `.footnote` `.primary`
(consequence copy, #95 D8).

**Detail map and directions (#150):** header → map preview → action row → data points. The
preview and the row are one `VStack(alignment: .leading, spacing: 12)` inside the page's 20pt stack.
The preview is a live, non-interactive `Map`, full content width, fixed 160pt, `{rounded.md}`
12pt, on a `{colors.surface-grouped}` ground (`secondarySystemBackground`) with the map clipped
inside, so loading and offline show a grey panel with the pin and nothing shifts: no spinner, no
failure copy (DS2). `MapCamera` centred on the pin at 300 m (DS1's ~400 m, tuned on the iPhone SE
simulator), north up, level, so both nearest cross streets are named on a 375pt phone at default
type (DS1); muted emphasis and the wayfinding include list (#154 DS8).
`BodegaPinView` at rest, unlabelled, centred, clear of the attribution band. The preview is a
`.plain` button alias of Show on Map with no chevron, pill or border (DS8); VoiceOver "Map", hint
"Shows this bodega on the map."; the `Map` keeps its accessibility children and the tap target
stops above the attribution band, so Apple's Legal link stays reachable. The row is a
`DetailButtonRow` with no title, leading: Directions first, `.borderedProminent` (the page's one
primary action) with `arrow.triangle.turn.up.right.diamond` (`figure.walk` is Streets Walked's,
DS5), then Show on Map `.bordered` with `map`, default control size (DS11). Directions opens Apple
Maps walking to the pin's coordinate, named for the bodega, signed in or not and with location
denied; if Maps does not open, "Maps didn't open." in `.footnote` `.primary` under the row,
announced, cleared on the next tap (DS10). Show on Map pops the detail and flies to the pin on Locate Me's
block-zoom camera and duration rule (#156: 420 m, pitched 55° unless Reduce Motion, compact
height or the user's level, see Motion), `easeInOut`, the pan kept under Reduce Motion, no
flight when the camera is already there (DS7, judged on centre, distance and pitch since #156);
the preview stays level and flat, so it no longer resembles the pitched landing (accepted, #156); from a pin-opened detail the zoom pop runs first and the camera flies after
the release. The pin stays in the selected look, its own pin and labelled first until the next
pin or cluster tap, placement or an add; VoiceOver hears "<Name>. On the map." once
the camera settles (DS9).

**Data points** (`DataPointsSection`, #70, #95 D9, #141, #194, #196): seven amenities (cat, hot food,
nicotine, beer, lotto, ATM, bathroom), in `BodegaFilter.Amenity` order on every surface, each with
one caption shared by onboarding, detail, the Add/Edit form and the Filters sheet. Bathroom is last,
captioned "Bathroom" with `toilet`, VoiceOver "Has a Bathroom". Three forms, and the first that fits
the content width wins (`ViewThatFits(in: .horizontal)`, no width hard-coded): one row of seven
symbol-over-`.caption2` columns, 16pt apart; else a `Grid` of four over three (Cat, Hot Food,
Nicotine, Beer, then Lotto, ATM, Bathroom), each column as wide as its widest cell, cells centred in
their column, 16pt between columns and 12pt between the two rows, the grid at its natural width on
the leading inset with the space to its right left empty on purpose, and the empty fourth slot
holding no view; else one leading symbol-and-caption row per point. Accessibility sizes always take the rows
(DD16). In the row and the grid a caption never wraps, shrinks or truncates (`.lineLimit(1)` and
`fixedSize` horizontally, no flexible spacer or frame), so a form that does not fit falls through
instead of squeezing; the symbol sits 4pt above its caption in a slot of one height for all seven
(24pt at Large, `@ScaledMetric` relative to `.caption2`), so captions share a baseline. No animation
between forms. The page inset is 16pt, so the content is 343pt wide on a 375pt phone and 370pt on a
402pt phone. Measured in #196 QA (iOS 26.5, English captions; the app ships English only): the row
is about 341pt wide from xSmall to Medium and about 344pt at Large (`.caption2` stays 11pt to
Large, the symbols grow), so a 375pt phone shows the row from xSmall to Medium and the grid from
Large through xxxLarge, and with Bold Text the grid already at Medium; a 402pt phone shows the row at
Large (Bold Text too) and the grid from xLarge through xxxLarge; a 440pt phone the row at Large and
the grid at xxxLarge; landscape the row. The grid is about 200pt wide at Large and 269pt at xxxLarge,
so it holds on every phone through xxxLarge with room to spare. Both phones take the rows at the
accessibility sizes. Against #194's stacked rows, the section from Show on Map to the Photos header
is about 115pt shorter at Large on 375pt and about 110pt shorter at xLarge on 402pt. An eighth point
takes row two, column four, and the widths are measured again; a ninth needs a design pass.
Presence is shape plus contrast: present, symbol and caption `.primary`; absent, the same symbol and
a struck-through caption in `textMuted`, with no opacity dimming. D9 prefers a symbol's `.slash`
variant, but none of the seven has one in iOS 26 (`banknote.slash` and `toilet.slash` do not exist
either; checked against the runtime's SF Symbols list; `TextContrastTests` fails if one appears), so
the strikethrough is the shape cue for all. A `toilet.slash`, should one appear, is not adopted: the
strikethrough stays the absent cue for all seven so the points read alike (#194). VoiceOver reads
the caption with a Yes or No value; the symbol is hidden. Hours times and review dates are `textMuted` too.

**Search result row** (`BodegaRow`, #68; the List tab's row until #213): name `.headline`, address `.subheadline` `textMuted` (#95 D6), both wrapping
at every size and never truncating. The distance (`AppCopy.distanceValue`, `.value` kind) is
`.subheadline` `textMuted` with monospaced digits, trailing the name on its first baseline with at
least 8pt between, one line, while the whole row fits on one line; otherwise, and always from
`.accessibility1` up, it is a third leading line under the address and may wrap (the `ReviewRow`
idiom). While location is authorized with full accuracy (Precise Location on) the slot is reserved (a hidden placeholder as wide as the
widest value, "Around the corner" or "2,450 miles", side by side, an empty line stacked; "Under 0.1 miles" is among the sizing values since #249) and the value fades in
and out over it with a 0.2s opacity-only `easeOut` (`BrowseMotion.Distance.appearSeconds`); a
value that changes is not animated. Not authorized: no slot, and the row is name over address.
VoiceOver reads one element, "Name, address, 2 blocks from you.", with the hint "Shows it on the
map." in the Filters sheet. The #20 duplicate sheet uses the same row with no distance. The
distance is straight-line from the location fix to the pin, a folk estimate like every map app's
list distance, not blocks walked; a block is a street block at 20 to the mile. No permission, a
coarse or expired fix and Precise Location off are silent states: no hint, no footer, no spinner,
no red; with Precise Location off no slot is reserved either. Denied users get no Settings nudge.
(The one-time Distances tip left with the List, #213.)

**Filters sheet** (`BodegaFilterSheet`, #213 DS4, DS5): sections Search, Results (only while the
trimmed text is not empty), Must Have; inline title "Filters", Clear Filters (leading; clears the text
and the switches, disabled when nothing is on) and Done. `[.medium, .large]`, `.large` only at
accessibility sizes. Search: one text field with a leading `.secondary` `magnifyingglass`, its section
header "Search" as its visible label, prompt "Name or address", a trailing `xmark.circle.fill` clear
button (44pt target, VoiceOver "Clear Text") while there is text, no autocorrection or
auto-capitalisation. The sheet opens unfocused; focusing the field raises it to `.large`; the
keyboard's Search key only drops the keyboard. Pins narrow as the text changes, and the text counts
one on the Filters badge, like each switch. Results honour the whole filter, so rows and pins agree,
and come from a fetch of every bodega (`BodegaSearchViewModel`, #213 eng R1, which pages past
PostgREST's 1,000-row cap since #100), not the map's loaded rows, so a bodega across the city is found
after Locate Me put the map in nearby mode. Order: nearest first by straight-line distance from the
usable fix (refreshed when the sheet opens), newest first (fetch order, local additions in front)
without one; nothing hints at the order. States: loading shows nothing for 0.5 s, then one centred
spinner row; matches are rows; a search-only miss is "Nothing called “<query>.”" over "Try the cross
street." (`.subheadline` `textMuted`); a miss with Must Have on is "Nothing with all of that." and a
`.bordered` Clear Filters that drops the switches and keeps the text (DD6); a failed fetch is "Couldn't
reach the map." in `.primary` and a `.bordered` Retry, the text and switches kept. A row tap clears the
search text (the switches stay), closes the sheet, then flies the map to the pin and spotlights it
through Show on Map's event (`.showOnMap`, the same camera, landing and announcement); the row never
opens the detail itself. Must Have is seven rows (ATM, then Bathroom last, #141, #194); on 667 pt
screens they run past the `.medium` fold and the sheet scrolls, which is accepted. (The List Order
section left with the List in #213; the stored `listOrder` default is left in place, unread.)

**Photo viewer** (`PhotoViewer`, #107): gallery thumbnails are 120pt buttons, 12pt radius, each
the source of a `.fullScreenCover` that zooms out of it (a crossfade under Reduce Motion) and back
into the current photo's thumbnail, which the gallery scrolls into view first. The viewer pages
a snapshot of the gallery (`TabView(.page)`), always dark as in Photos, on the dark
`systemBackground` with semantic colors only. Each page is a `UIScrollView` zoom page: pinch 1x
to 4x, double tap 1x / 2.5x at the tap, paging only at 1x. Controls are system Liquid Glass
toolbar buttons with 44pt targets: close (`xmark`) leading, the counter ("3 of 12", `.subheadline`,
monospaced digits) as the principal item, an `ellipsis.circle` menu with Flag Photo trailing, whose
flag sheet and thanks alert open over the viewer. The flag sheet is a standard form and keeps the
system appearance (light in Light Mode); only the viewer itself is forced dark. Controls show on open and never auto-hide; a
single tap (once a double tap has failed) toggles them with the status bar and home indicator
(0.2s `easeOut`, opacity only; `PhotoMotion`); under VoiceOver they stay. At 1x a downward drag
moves the photo and fades the ground; past 100pt or a fast flick it closes, else it snaps back.
Loading is a `ProgressView`; a failure is the `photo` symbol `.secondary`, "That one didn't load."
`.primary`, and a `.bordered` Retry that reloads that page only. VoiceOver: thumbnails read
"Photo N of M" with the hint "Opens full screen."; a page is an image with the same label and the
actions Zoom In and Reset Zoom; a page change announces "Photo N of M."; escape closes, and focus
returns to the current photo's thumbnail. A captioned photo shows its caption in an opaque band
over the bottom of the page while the controls are up, the photo fitted and centred in the space
above it; the page itself stays full screen (`.body` `.primary`, 3 lines, 16pt inset, no gradient);
"More" expands it into a scroll capped at half the screen, and it hides with the controls. A
thumbnail's VoiceOver value is its caption; after the flag sheet closes, focus returns to the menu.

**Add Photos sheet** (`AddPhotoView`, #107 PR 2): opens the moment the picker (up to 10, in
selection order) closes, titled "Add Photos" with the bodega's name as the subtitle. One pick gets
the large preview (fit, max 360pt, 12pt radius) with the caption below; two to ten get an
inset-grouped list of rows: a 64pt 12pt-radius thumbnail that opens the viewer on the batch (no
menu, no captions), the caption field, and the status. Rows stack at accessibility sizes and
otherwise use `ViewThatFits` (the `BodegaRow` idiom). A placeholder row (grey tile, spinner) stands
in while a pick is prepared. Status is neutral and shape-coded: nothing while waiting, an untinted
spinner while preparing or uploading, `checkmark.circle` `.secondary` once up,
`exclamationmark.circle` `.primary` with "Didn't go through" on a failure; never red or green. A
caption locks (plain `.body` text) once its upload starts; the counter shows from 120 characters
(`.footnote` `textMuted`, monospaced, red only over 140). Return moves to the next caption. Rows
remove by swipe or the VoiceOver Remove action. The leading button is Cancel, Stop during a pass,
Done once one photo is up; with an unsent caption it asks "Discard N photos?". The footer carries
"Uploading 3 of 8." or, after a failure, "2 went up. 1 didn't. Try again." with "Retry N" in the
trailing button. When it closes, the new thumbnails insert at the front of the gallery and it
scrolls to its leading edge.

**Your Blocks sheet** (`YourBlocksSheet`, #108 PR 2, D7, D8, D11): opened by the map's floating
Streets Walked button whenever it shows a percentage or a failed count (`{components.map-floating-buttons}`,
VoiceOver label "Your Blocks", hint "Shows your block counts." in every region (#249 DS4.6; "Shows
blocks walked in each borough." before); the Streets Walked menu's
first item until #213 PR 2), and focus returns to that button when it closes; opening it brings the
counts up to date and loads the street data even with no history. Inset-grouped `List`, inline title
"Your Blocks", Done, `.medium` and `.large` (`.large` only at accessibility sizes), opaque
(`systemGroupedBackground`) at both detents, because the counts are `textMuted` data lines, which
belong on opaque surfaces only, and iOS 26 otherwise draws a `.medium` sheet as glass. Section 1 is
New York City, "412 blocks" with "of 99,360" in `textMuted`; section 2 is Manhattan, Brooklyn,
Queens, Bronx, Staten Island, each "412 of 9,300 blocks" in `.subheadline` `textMuted` under the
name in `.body`, the percent trailing in `.body`, all monospaced digits. The percent format (#213,
owner decision 2026-11-30, shared with the floating button): 0 walked "0%"; a nonzero count under
0.1% "<0.1%"; under 10% one decimal rounded down ("3.2%"); from 10% a whole number rounded down
("10%"); computed in integers and printed with a fixed ".". Rows stack at accessibility sizes and otherwise use
`ViewThatFits` (the `BodegaRow` idiom). No progress bars, no display register, no cyan (the sheet
is numbers, not the overlay), with two exceptions: the tier dots of the Milestones section
(#280 DS4, below), and the badge artwork of the screens it pushes, the trophy case (#323) and Neighborhoods, with its
borough maps (#297 DS15). A status section comes last, below the counts (and the Motion row,
when it shows) and in every count state, failures included (#213 PR 3; first until the owner moved it
the same day, since the counts are what the sheet is opened for): one `.body` `.primary` line, "Recording is on.", "Recording is
off. Your blocks stay." or "Recording is paused. Your blocks stay.", with a plain tint action row
under it: Stop Recording (stops in place, the sheet stays), Start Recording (closes the sheet, then
runs the Settings menu's Start Recording path, so the system prompt never stacks on the sheet), or
Open Settings while paused for something Settings can fix (#123 DS3); restricted has no action.
Footer: "A block counts once you've walked most of it. Your walks stay on this phone unless you
share one." (#177), plus "Without Motion & Fitness, rides are filtered by speed only." when it
applies; the status lines left the footer with #213 PR 3. States, failure > counting > zero: "The street map didn't
load. Your walks are still saved." in `.primary` replaces both sections, as does "Your blocks
couldn't be counted. Your walks are still saved." when the first count fails and its one automatic
retry fails too (#113; reopening the sheet counts again); a Clear History during the first count
ends on zero; a first count shows "—" and, after 0.5s, "Counting your blocks…" under the city; a
recount keeps the last counts; zero adds "Walk somewhere. This fills in on its own." under the city (not
while paused).
Someone already recording whose Motion & Fitness was never asked gets an Allow Motion Access row;
after a denial it is Open Settings. VoiceOver: each row is one element, "Manhattan, 412 of 9,300
blocks, 4.4 percent."; "<0.1%" reads "less than 0.1 percent", "—" reads "counting".

**Milestones record** (`MilestonesContent`, `MilestoneRowView`, #280 PR 2, DS1, DS4, DS7
to DS9, DS11 to DS13): a "Milestones" section in Your Blocks, after every region's areas and freeways and
before the Motion row and status. Its last row, See All, opens the trophy case (#323, below), which has every
place where the section has six. The section holds the three latest earned, newest first, each
titled as an event ("Reached ten percent of Manhattan."), then up to three others under way, nearest
their next tier first; one row per place, so a place's newer tier replaces its older one. At most one of
the latest is a first, the newest, so a day of firsts leaves the other slots to tiers (or empty); it stands
for the place it names, which is then not under next, and gives way when that place has a tier. Row: the name in `.body`; its
tiers as the trail's dots, 9pt at every text size, 8pt apart, in the region's walked colour (Increase
Contrast by the asset's slots), a filled dot earned and a 1.5pt ring not, so shape carries it and not
tint; then "3.2% now · 5% next" in `.subheadline` `textMuted` with the latest tier's date trailing ("Oct 30,
2026"; "October 2026" when no day is known), monospaced digits. A first has no dots and its date on the title's
line. A freeway has no dots: its state is text, "48% of main lanes · 95% each way next", then "Earned · 97% of
main lanes"; the words say what the percent is of, because the Freeways row above counts the whole length
(#280 D6). A freeway with no direction data says "95% next". The number is always the one now, so
a count that dropped reads as it is beside the tiers kept. A line with a date stacks when it does not fit and at the
accessibility sizes. States: a first count shows "—" (as each number does if the ledger already has rows);
nothing earned is "Nothing yet. One percent of Manhattan is 93 blocks." in `.primary` over the nearest three;
a region with no count shows its earned rows without a
number; when the counts fail the section hides with them. Showing it marks nothing seen. Its rows
do not open, but for a neighborhood's and the Neighborhoods row (#297, below).
VoiceOver: each row is one element, "Manhattan, 2 of 7 tiers, 5.1 percent now, 10 percent next, October 30,
2026."; Back returns focus to See All.
A neighborhood (#297 DS5, DS8, DS11) has a row in the section only, like any other: "Walked half of Greenwich
Village.", four dots (a quarter, half, three quarters, finished), "59% now · 75% next"; under way from its first
walked block; it opens the neighborhood's own screen, hint "Shows the neighborhood.". The trophy case has none: there are
197, on a screen of their own. Its dots are what was earned and stay; the percent is the
number now, rounded down, so it never shows a tier's number before the tier is earned. VoiceOver reads the dot
between the places of one neighborhood ("SoHo · Little Italy") as a pause, here and in every other name.

**Neighborhoods** (`NeighborhoodsScreen`, `NeighborhoodBadgeView`, `BoroughMapView`, `NeighborhoodDetailScreen`,
`NeighborhoodsContent`, #297 PR 2, DS1 to DS6, DS9 to DS15; the badge and the layout are the owner's, from a board): the
row "Neighborhoods" in Your Blocks' Milestones section, above See All, with "9 of 197 started" trailing in `.subheadline`
`textMuted` (under it where it does not fit), pushes a screen of that name in the same sheet, with Back and Done.
One 12pt panel per borough on the grouped ground, 24pt apart, 16pt inside. On top the borough's map, 150 by 300pt at most,
beside its name in `.title2` bold and "9 of 32 started" over "1 finished" in `.subheadline` `textMuted` (none finished, no
second line); over them at the accessibility sizes. On the map every neighborhood is a 0.6pt `systemGray` outline (1.2pt
under Increase Contrast), one under way has its walked streets in the walked colour, 0.55pt, and a finished one is solid,
edged in the panel's colour so two side by side stay two. Under a divider the badges: three columns where a cell is at least
104pt, more from 540pt wide, two at the accessibility sizes, fewer while a word of a name is wider than a cell; 6pt between
columns, 14pt between rows, top aligned. A cell is the badge, the name (`.caption` semibold, up to three lines, a longer one
cut there; whole at the accessibility sizes and on the neighborhood's own screen) and the percent now, or "Finished"
(`.caption` `textMuted`). After the last borough, in `.footnote`
`textMuted`: "A neighborhood is finished at 95% of its blocks." No search.
*The badge* is the neighborhood's shape, 80pt here: its outline in the walked colour, 1.8pt (2.4pt under Increase
Contrast), the walked streets in it at 1.1pt, and under it four dots, the record's own. Strokes grow with the badge. The
streets not walked are `systemGray3` hairlines, from 120pt up only, or a neighborhood of 1,597 blocks turns into a grey
wash. Finished, it is the shape with its walked streets in the walked colour at 0.9pt, on a solid circle of the walked
colour that fills the 80pt, and no dots. The shape is white in light mode; in dark mode, where the walked colour is
pale, it is the surface the badge sits on (`secondarySystemGroupedBackground` in the grid, `systemGroupedBackground` on
the neighborhood's screen), as if cut out of the circle: white on #5AE3FF is about 1.5 to 1 (DS2 as amended
2026-12-26). Increase Contrast does the same with its own walked colour. The shape is 3 to 1 or better against the circle
in all four (`NeighborhoodBadgeOutlineTests`). A separate piece of the neighborhood under 2% of its largest piece's area
is not drawn in the badge, nor are its streets, and the badge is fitted to the rest; the borough's map has every piece,
and the counts are of every block. So under way is lines and finished is a solid circle: no state is ever a
tint of cyan, which is 3.3 to 1 on the light grouped ground.
Only a neighborhood with progress has a badge: a block walked now, or a tier earned. A borough with none is not shown. The
borough walked in last is first (a block walked for the first time, or a tier); in it, those under way by the fewest blocks
to the next tier, then the finished, newest first, ties by name. The order holds while the screen is open; numbers and
pictures change in place. The dots and the finished look are what was earned and stay if a count drops; the percent is the
one now, rounded down.
*A neighborhood's own screen*, from its badge: the badge at 30% of the height, 120pt at least, so its unwalked hairlines
show at the medium detent too, and 200pt at most, the name in `.title2` bold on as many lines as it takes, a dot between
places ending a line and never starting one (the bar has no title), "58% · 155 of 268 blocks" in `.body`, then "A quarter",
"Half", "Three quarters" and "Finished", one row each, with the day it was earned trailing, "46 more blocks" on the next
one, and nothing on a later one. An earned Half or Finished has a chevron and opens its own medal, hint "Opens the medal.";
Done there comes back. One finished whose count has dropped reads "Finished · 91% now".
What leads where (DS9): a neighborhood's small medal and notification open its own screen with Neighborhoods behind it; a
fan or a notification that is all neighborhoods' opens Neighborhoods (hint "Opens Neighborhoods."), and one with any other
milestone in it the trophy case; half and finished open the milestone screen. Back, and VoiceOver with it, returns to
the badge or row it came from.
States: a first count shows every borough's map and name with "—" for each number, and "—" in the row; nothing walked is
"0 of 197 started", and "Nothing yet. Walk a block and its neighborhood shows up here." on the screen; a refused sidecar has
no row; a failed first count is Your Blocks' line, and a later failure keeps the last numbers; a picture that cannot be drawn
leaves the outline. The row shows whenever New York City has a count, whichever region is active.
Pictures are drawn off the main actor for what is on screen: the outline is there first, and the streets come in with a
0.15s cross-fade, none under Reduce Motion.
VoiceOver: a badge is one button, "Greenwich Village, 58 percent now, 2 of 4 tiers, 75 percent next.", or "Greenwich
Village, finished October 30, 2026, 97 percent now.", hint "Shows the neighborhood."; a borough's map is one element,
"Manhattan, 9 of 32 neighborhoods started, 1 finished.", and its name a heading. A tier's row is "Half, November 21,
2026." or "Three quarters, 46 more blocks."; a later one says "not yet", since "Finished" alone would say it is.

**Trophy case** (`TrophyCaseScreen`, `TrophyCaseContent`, `TrophyBadgeView`, `BadgeGrid`, #323 PR 1, and
`MilestoneDetailScreen`, `MilestoneDetailContent`, `BadgeDetailScreen`, PR 2, DS1 to DS13; the looks are the
owner's, from a board): titled "Milestones", pushed by See All in the same sheet, with Back and Done. It is every milestone there is but the neighborhoods', as badges drawn from the walker's own data, never from an image.
*Layout* (DS10, DS13): the Neighborhoods screen's. One 12pt panel per region on the grouped ground, in Your Blocks'
order, 24pt apart, 16pt inside; the region's name in `.title2` bold; then a grid per family under its subhead in
`.subheadline` semibold `textMuted`: "Places" (the total, the areas, and in New York City the Neighborhoods tile last),
"Distance", "Freeways" (those started or finished, by number). A family with no cell has no subhead. "Firsts", newest
first, is the last panel and has none. Columns, gaps and what happens at the accessibility sizes are Neighborhoods'.
*A cell* (DS6) is the badge, its dots, the name (`.caption` semibold, up to three lines) and one line in `.caption`
`textMuted`: a place "5.1%"; a freeway "48%", or "Earned"; distance "733 blocks" or "112 miles"; a first its date.
*Place* (DS1): its outline in the region's walked colour, 1.8pt at 80pt (2.4pt under Increase Contrast), with its walked
streets in it at 1.1pt and, where the region drives, its driven streets over them in the `driven` gold; nothing walked is the
outline alone. The outlines are generalised and leave out a piece under 2 percent of the largest (Governors, Liberty and
City Islands, Catalina): a street more than 200 m outside the outline is on one of those and is not drawn, though it is
counted. With every tier (DS7) it is cut out of a solid circle, streets in it at 0.9pt and no dots, as a finished
neighborhood is.
*Dots* (DS2): a place's seven tiers and a distance's five or six are dots of 6pt, 4pt apart, here only; the record's are
9pt.
*Freeway* (DS3): its number on the app's own plain marker, not a route shield, outlined in gold at 2.4 hundredths of the
badge and filled from the bottom, gold at 30%, by the share its caption shows (main lanes, both ways). No line of it is drawn
anywhere. Earned (DS7), the marker is solid with the number cut out.
*Distance* (DS4): a struck medal: a solid circle in the walked colour with the newest tier earned and "BLOCKS" or "MILES" cut
out inside a hairline ring. None earned: the same face as an outline, with the next tier's number.
*Neighborhoods tile* (DS10): New York City's last place, and no badge of its own: Manhattan's and Brooklyn's outlines side by
side and overlapping a little, 40 hundredths each, in `textMuted` with their walked streets in the walked colour, both at
0.65 hundredths, centred on a rounded rectangle of `tertiarySystemGroupedBackground` with corners of 10 hundredths. No dots;
their space is kept so its name stands on the row's line. Under it "Neighborhoods" and the caption of its row in Your
Blocks, "9 of 197 started".
*Firsts* (DS5): a ring of 2.25 hundredths and a glyph in the walked colour, lighter than a tier on purpose: a pin (first block
in a place), footprints (walked), a car (driven), a road (freeway).
Under way and earned differ by shape, never by tint alone. Every solid badge is cut out in white in light mode and, in
dark mode, in the surface it sits on (DS8). Numbers in a badge scale with it and not with the text size: the cell says the
same. Marker, medal and what is cut out of them are 3 to 1 or better in light, dark and both Increase Contrast appearances
(`TrophyBadgeTests`).
*A milestone's own screen* (PR 2), for a place, a distance or a freeway, is laid out as a neighborhood's: the cell's
badge with its dots, at 30% of the height, 120pt at least and 200pt at most, by the same views, solid where the cell's
is and cut out in `systemGroupedBackground`; the name in `.title2` bold ("Manhattan", "Blocks walked in New York City",
"The 405"; the bar shows none); the number now in `.body`: "5.1% · 480 of 9,300 blocks", "733 blocks", "112.4 miles"
(with the tenth the cell leaves out), "48% of main lanes". Then a row per tier, lowest first, "1%" to "100%", "100
blocks", "10 miles": the day it was earned trailing, on the next one "46 more blocks" or "137.6 more miles", which with
the number now adds up to the tier, and nothing on a later one. A freeway has one row, "Each way", with its date, or
"95% each way", and "North 62%" and "South 34%" under it in `.subheadline` `textMuted`. One whose two ways are not told
apart (the Bay's 4, 80, 160, 205 and 980, the 47) is judged on both together, so nothing is said of a way: "Main
lanes", with its date or its Your Blocks row's "95% next"; so is any freeway's row in a region with no count. No line of a freeway here either. A big tier earned has a chevron and opens its medal, hint "Opens the
medal."; Done there comes back to the row. The tiers are what was earned and stay; the number is the one now.
*What leads where* (DS11, DS12): a place's, a distance's and a freeway's cell opens its own screen, hint "Shows the
milestone."; one with a big milestone not celebrated yet opens that medal first, hint "Opens the medal.", and Done
lands on its own screen, which is under the cover before the cover leaves. The tile opens Neighborhoods, hint "Opens
Neighborhoods."; a first's cell opens nothing and is not a button. One small milestone's medal on the map, or its
notification, opens its own screen with the trophy case behind it at its cell; a first's, which has no such screen, the
trophy case at its cell; several, not all neighborhoods', the trophy case at the first one's cell, by scrolling to the
panel and then to the cell. Back returns to the cell, VoiceOver too.
States: a first count shows every panel and name at once with "—" for each number, and on the distance face; nothing earned is
"Nothing yet. One percent of Manhattan is 93 blocks." in a panel over the others, the places as outlines with seven rings; a
region with no count has only what was earned, with dates and no numbers; a failed first count is Your Blocks' line, and
one that fails while the screen is open keeps the last numbers. Showing it marks nothing seen. A milestone's own screen: "—"
for the number while a first count runs, with every tier and the dates there are; a region with no count has the dates and
no number, and nothing about what is left; a failed count as here.
Pictures are drawn off the main actor for what is on screen: the outline first, then the streets with a 0.15s cross-fade,
none under Reduce Motion, which is the only motion.
VoiceOver: a cell is one element with the record's sentence, "Manhattan, 2 of 7 tiers, 5.1 percent now, 10 percent next,
October 30, 2026.", "The 405, 48 percent of main lanes, 95 percent each way next."; region names and subheads are headings.
On a milestone's own screen a tier's row is "5 percent, October 30, 2026.", "10 percent, 46 more blocks.", "25 percent, not
yet." or "Each way, 95 percent each way, North 62 percent, South 34 percent." ("Main lanes, 95 percent
next."), and the name is a heading.

**Milestone medal on the map** (`MilestoneMedalLayer`, `MilestoneMapMedal`, `MilestoneOffer`, #307; it replaces the
milestone card of #280 PR 3): the bottom slot's object for milestones not yet seen, with no card, button or close. It
stands bottom leading, 16pt in, on the cards' baseline, and the floating buttons stay on theirs: it and its rays end
12pt before them as measured, and it is 360pt wide at most. One big milestone: its medal, 96pt, on turning rays. One
small: 72pt, no rays. Several, and once ever the ones earned before Milestones first ran: a fan of up to three, 72pt,
newest in front, each next one 0.45 of a diameter to the trailing side, 8 degrees further round and a tenth smaller,
rays behind the front one, which alone is struck: the back ones are blank metal, since only a sliver of each shows. The
reveal's front medal has how many there are ("99+" from 100). The rays fade out over the last 16pt before each edge that
cuts them: the baseline, the buttons and the safe area. A medal here
has its number at 0.42 of the diameter and no rim words; a first has a symbol, `figure.walk` in the walked colour or
`car.fill` in gold, and a finished neighborhood a `checkmark` (#297 DS7). Each has a 2pt white outer rim (3pt under Increase Contrast) and a shadow (y 4, blur 10, black at
35%), so it stands off streets of its own colour.
Label: the milestone's name ("Ten percent of Manhattan."), "Three new milestones." or "Nine milestones so far.", never
"new" for the old ones; `.subheadline` bold, `.primary`, up to 3 lines, ending in a small `chevron.forward` in
`.secondary`, on `.regularMaterial` with the small card shadow, 20pt corners (a capsule on one line), tucked 14pt under
the medal's edge. From the accessibility sizes, or where a word would not fit beside the medal, it stands above it,
leading aligned, up to 4 lines; a word too wide for the line, or a title too tall for landscape, shrinks the text
instead of breaking or cutting it. Increase Contrast adds a 1pt separator stroke. The count line is not on the map.
A tap opens the milestone screen for a big one, the milestone's own screen (#323 DS11, above) for a small one, or for a
first the trophy case at its cell; several open the trophy case at the first one's cell, and the reveal at the top.
Neighborhoods lead to their own screens instead (#297 DS9, above). A tap with something over the map does nothing. A flick down sends it away. Either marks what it stood for seen; showing it marks nothing,
and it stays up until one of the two. One per open of the app: one on the map never grows, and one held back spends nothing.
Held back in placement, the first add and Rewind. VoiceOver: one button, "Ten percent of Manhattan. 960 of 9,300
blocks.", hint "Opens the medal.", "Shows the milestone." or "Opens Milestones." ("Shows the neighborhood." for a neighborhood's small one,
"Opens Neighborhoods." for several of them), with a Dismiss action and the escape gesture for the flick;
the title is said once when it drops. Its motion is under Motion.

**Milestone screen** (`MilestoneMomentView`, `MilestoneStage`, `MilestoneMedalView`, #280 PR 3, DS2, DS3, DS8,
DS9, DS11, DS12): a full-screen cover for big milestones only (a finished freeway, 10 percent or more of a place,
1,000 blocks, 100 miles, half of a neighborhood or a finished one), opened only by a tap, on the medal, a trophy case cell, a tier's row or a notification. `MilestoneStageLayout` places it. The burst's
coins and open rays pass behind the words while they fly; once the medal has settled, its faint rays end before
the words and buttons, and nothing is behind them. Portrait: on top a map of the place in the phone's appearance, 0.46 of the height (0.27 at the
accessibility sizes), its blocks fitted above the medal, which rests at 0.38 of the width (0.22) on the map's
lower edge; under it on `systemBackground` the name in the display register, the count, the date ("October 2026"
when the day is unknown), then Share `.bordered` and Done `.borderedProminent` pinned at the bottom, stacked at
the accessibility sizes. Landscape: map and medal (0.40 of the height) on the leading side, words and buttons on the other. Words that
do not fit scroll and fade out over a chevron. Beside an earlier day's date the count says it is today's:
"2,325 of 9,300 blocks now." The medal is gold for driving and the region's walked colour in the phone's own
appearance for walking (`MilestoneMedal.metal(for:in:)` is the one switch), so the Bay's is Pacific blue in light
and pale iron in dark. Letters are white where white has 4.5 to 1 on the metal and a near-black of it where not.
Gold is one gold in both; in light its rays and coins take the driven line's deeper gold, which shows on white. A
place that counts driven blocks reads "Of Blocks", not "On Foot".
A neighborhood's medal (#297 DS7) has its name on top and, for half, "50%" over "OF ITS BLOCKS"; for finished, a
`checkmark` at 0.3 of the diameter over "FINISHED". Never "ALL" or "95%": finished is 95 percent of the blocks. The
name on top (DS13, `MilestoneMedal.topLine`) is whole while it fits two lines at the rim words' least size (0.6 of
theirs); then its first place, with that place's own bracket. A bracket never moves to another place: "A · B (East)" is
"A", or "B (East)" if another neighborhood has an A. A bracket that does not fit beside its place takes a third line
("BEDFORD-STUYVESANT" over "(WEST)"; "50%" is then 0.3 of the diameter, not 0.34, to keep the words off the inner ring)
and is never cut; only a place is, with an ellipsis. The title always has the whole name. Its map fits the
neighborhood's outline and lights its walked blocks only; half counts up to 50, and finished has no counter, as a
freeway has none.
Motion is under Interaction. VoiceOver gets the still screen, focus on the name, then count, date, Share, Done.
**The permission row** (`MilestoneNotifyRow`, #280 PR 4, DS10): on the resting screen of the first new milestone opened,
16pt under the date and scrolling with the words, "Get these when they happen." in `.subheadline` `.primary` beside
Notify Me, `.bordered` at the regular size, a 44pt tap target, stacked where they do not fit. It comes up with the date
and buttons. The system prompt comes from Notify Me, or from the Settings menu's Milestone Notifications when the row was
passed over, and never by itself. Shown once ever: whatever the answer, or none, the row is not on a later screen, and
never on an old milestone's. Shown means Notify Me came into view: at the largest text sizes the row starts below the
fold, and one that was not scrolled to comes back on the next new milestone. After the answer it goes, and VoiceOver returns to the name.

**Milestone notification** (`MilestoneNotifications`, `MilestoneBackgroundPass`, #280 PR 4, DS7, DS10, DS13): local, sent
while the app records in the background, at most one per pass and one pass per 5 minutes. The medal's words: title
"Ten percent of Manhattan.", body "930 blocks." for a share of a place; the name alone for the rest ("First block in
Brooklyn.", "All of the 405."); a neighborhood's "Walked half of Greenwich Village." with "102 blocks."; "Three new milestones." for several. Plain, never "just", no badge, the system's own
sound. While the phone is driving (Motion & Fitness has it in a vehicle, or its last fix is faster than 7 m/s) it is
passive: no sound and no banner, only the list. Never for a milestone from before Milestones first ran. A tap marks what it names seen
and opens it on the map once nothing else is up (a pushed detail is popped; a sheet is waited for, as a walk link
waits): a big one's screen, with its celebration if it has not played, the list at a small one's row, the list for several, and
for neighborhoods their own screens, as from the medal (#297 DS9). No
medal drops while a tap waits. Clear History takes delivered ones away.

**Milestone picture** (`MilestonePicture`, #280 PR 3): the Share a Walk picture's size and band (360 x 450pt at
3x, black, #1C1C1E band, "My Bodegas"), with the medal on its rays where the map would be, then the name, the
count and the date. No map, route, street or coordinate, no link; the share sheet gets the picture and the name.
A neighborhood's has its published outline on the rays in the medal's place, 240pt at most, a 4pt line in the
walked colour over a 30% fill of it, and never a street in it (#297 E5).

**Your Walks sheet** (`YourWalksSheet`, `WalkCalendarView`, `WalkDayView`, `WalkProgressChart`, #170
PR 1 and PR 2, DS1 to DS8): opened in one tap by the top bar's Your Walks button, `calendar`,
label "Your Walks" (#213 DS3; a Streets Walked menu item before), hint "Shows the days you walked
and your progress.", there with or without history (no history shows the sheet's own empty state)
and hidden only when Streets Walked is unavailable; VoiceOver focus returns to the button when the
sheet closes. `NavigationStack`, inline title "Your Walks" (a
tap on it scrolls to the current month), Done, `.large` only, opaque `systemGroupedBackground`, bare
ground, no card around the grid or the chart, no display register. Under the title a segmented
Calendar / Progress / Recap switch at the 16pt inset, opening on Calendar (on Recap at a month when
the sheet is opened for one, #221 E13); the states with no grid (street data failed, days failed, no
history) show the same lines on every tab. A tap on the title does nothing on Recap, and its "Show
This Month" action is Calendar's only (#221 DS3); Share a Walk shows on Calendar and Progress and hides on Recap (one share action per
screen, #221 DS3). A walk day starts at 4 a.m.
New York time. The Calendar is
one vertical scroll of months, the first walked month to the current one, opened at the bottom (no
chevrons, no paging, no empty-month pages). Each month: "November 2026" in `.headline` (header trait),
then "8 days · 24 new blocks" in `.subheadline` `textMuted` (none for a month without walks), then the
weekday initials (`.caption` `textMuted`, hidden from VoiceOver) and the grid, edge to edge (the Layout
exception), cells at least 44pt, numbers `.body` monospaced and capped at `.xxxLarge`: a walked day's
number is `.primary` over a 6pt `walked` dot 4pt below (scaled), any other day's is `textMuted`; today
is bold in the normal text colour (`.primary`), walked or not, never green. A day gets a dot only when a block was walked on it (eng E3). At
accessibility sizes each month lists its walked days instead, date (`.body`) over "14 blocks, 9 new ·
1.4 miles" (`.subheadline` `textMuted`), fully scaling; the swap is the 0.25s opacity change. Under a
month with estimated days: "Some days are estimates. Rides may be counted." (`.footnote`
`textMuted`). Sheet footer: "A block counts once a day. Miles count walking on streets, repeats included. Days start at 4 a.m.",
plus "Today shows up once it's counted." while recording. States, failure > loading > empty: Your
Blocks' street-map line, or "Your days couldn't be loaded. Your walks are still saved.", in `.primary`
with no grid; a first read shows this month's grid with muted numbers and "Finding your walks…" under
the title from 0s; a refresh keeps the last result; no history shows "No streets yet." / "Walk
somewhere. This fills in on its own." (the section empty state) with the recording lines and Open
Settings as in Your Blocks; history with no walked day shows the grid and "No blocks counted yet.".
A walked day pushes the day: title "Nov 3, 2025" inline; the map level, north-up, muted, wayfinding
POIs only, fitted to the day's runs with 15% padding and a 300m floor, pan and zoom only, no pins, the
shared trail (`WalkedTrail`) at the main map's bands, "Zoom in to see your blocks." over it past the
run cap, at least 200pt tall (the page scrolls when the bar leaves less); under it a bar on the opaque
ground, "14 blocks" `.body` `.primary` then "9 new" `textMuted` (left out at zero), over "1.4 miles"
`.subheadline` `textMuted`, monospaced digits, stacking at accessibility sizes, plus the estimate line
on an estimated day. Clear History with the sheet open empties it and pops an open day. VoiceOver: a
walked day is one button, "Tuesday, November 3, 14 blocks, 9 new, 1.4 miles." with "today" after the
date and "estimate" at the end when they apply; other days read the date only and are not buttons;
the day map is one element, "Map of this day's walk.", with the counts as its value.
Progress (PR 2, DS6): a header, "312 blocks" in `.title2` `.primary` over "40 new in the past month."
(week, month, 3 months, year; the gain measured from the count just before the range starts, on the
line) or "Since Mar 2024." for All, `.subheadline` `textMuted`, monospaced digits; the count is Your
Blocks' citywide number, and the line is never shifted to meet it (a saved block with no day stays in
the count and out of the line). Then the chart, 240pt tall at the 16pt inset: cumulative walked blocks
citywide, one value per walk day with days without walks flat, a 2pt step line in the `walked` cyan
with round caps, no area fill, no gradient; a single day draws a point. Y-axis on the trailing edge
from the range's minimum to its maximum (from zero for All; a flat range gets a block either side),
whole-block gridlines whose top is always the range's maximum, labelled (every block up to a span of
5, else 1, 2 or 5 times a power of ten with no tick less than a step under the top); x labels: today
always ("Wed" in a week, "Nov 18" otherwise), ending at the plot's edge, then every other day of a
week, every seventh day back from today in a month, each month's first in 3 months ("Sep"), each
quarter's first in a year (January as "2026"), after their gridlines as Swift Charts places them, the
one before today left out when the two would not sit 8pt apart on a 300pt plot (an iPhone SE's); the
axis labels stay at the default text size (a month's dates overlapped at larger sizes) while the header
scales fully. Under the chart a segmented range picker (between the two charts since #188), 1W, 1M, 3M, 1Y, All, opening on 1M, read as "1
week", "1 month", "3 months", "1 year", "All"; a range change is the 0.25s opacity change, Reduce
Motion included; then the sheet footer and the recording line, as under the Calendar. Scrubbing
(Swift Charts' x selection) shows a 1pt `textMuted` rule and a cyan point on the day under the finger
and swaps the header to that day's count over its date ("Nov 3, 2025") at a fixed height, both
versions laid out with one hidden; lifting clears it; no haptic. A first read shows "Finding your
walks…" under the title over the chart's empty room with the range picker disabled; history with no
walked day shows the flat line at zero and "No blocks counted yet.". VoiceOver: the header and chart
are one adjustable element, "Chart of the blocks you walked.", valued "312 blocks, 40 new in the past
month." at rest; swiping up or down steps a day at a time from today ("298 blocks, Nov 3, 2025."),
stopping at both ends; it carries an Audio Graph of the range's days.
Since #188 the range picker sits between two charts (`WalkDailyBarsChart` under it), 16pt under the
line's plot and 24pt over the bars' heading, outside both charts' fading subtrees so it keeps
VoiceOver focus. Both plots share one x-domain, half a day past the first and last days (-1 to 1 for
a single day), with ticks spaced for that width, the same gridlines and today's label, and one
fixed y-label column (the wider of the two charts' top labels, monospaced digits), so a day sits at
the same x in both. The bars: heading "Blocks per Day" (Week, Month, Year: up to 31 days daily, up
to 124 weekly from the Calendar's first weekday, up to 1,095 monthly, then yearly; civil months and
years, the first and last clipped to the range) in `.headline` `.primary`, 4pt over a second line
in `.subheadline` `textMuted`, monospaced digits: at rest the legend (8pt squares scaled with the
text, 4pt to "New" and "Walked Before", 12pt apart, stacked when they do not fit), for a range with
no counted block "No blocks counted in the past week." in its place (the y labels hidden, nothing
centred); while scrubbing the bar's counts and dates, "19 blocks, 12 new · Nov 3", "64 blocks, 22
new · Nov 9 – 15", "Nov 2026" or "2026" for a whole month or year, its dates for a clipped one, at a
height reserved for the longest the range can show (counts over dates at accessibility sizes). Then,
12pt under it, the 140pt plot: each bar its new blocks in solid `walked` under the blocks walked
before in the 35% tint closed by a 1pt solid outline inside its bounds (drawn from the chart's own
positions, as Swift Charts cannot stroke a rectangle mark); square corners, a tenth of the unit
inset each side (at most a quarter of a clipped bar's span), never wider than 36pt on a 300pt plot;
the y-axis from zero to the largest bar's total. Grouped bars add up their days, and say so 8pt
under the plot in `.footnote` `textMuted`: "Each bar adds up its days."; 24pt to the footer. A
finger on either plot shows the 1pt `textMuted` rule on the same day in both (in the bars, from the
bar's top up, never across one, since the tint is see-through; no bar dims), swaps both second lines, and a range change clears it. The bars are one
adjustable VoiceOver element, "Bar chart of blocks per day.", valued "Blocks counted on 12 days in
the past month." at rest, stepping through every day or period of the range, zeros included
("Tuesday, November 3, 14 blocks, 9 new.", "November 9 to 15, 64 blocks, 22 new."), with an Audio
Graph of the same points. A first read leaves the bars' room empty with no heading.
The day map is `WalkRunsMap` (#177), which the Share a Walk work extracted unchanged; it gains the
VoiceOver actions Zoom In, Zoom Out and Show Whole Walk (DS6), so "Zoom in to see your blocks." can
be acted on without a pinch.

**Share a Walk form** (`ShareWalkSheet`, `ShareWalkForm`, #177 PR 1, DS4): opened by
`square.and.arrow.up` in the label colour on glass, `.topBarLeading` on Your Walks' root (both
tabs) and `.topBarTrailing` on a walked day, VoiceOver "Share a Walk" with the hint "Picks days to
send."; hidden while the history loads or has no walked day. A walked day opens it on that day,
Your Walks on the most recent walked day (eng E4). `.large` only, opaque `systemGroupedBackground`,
`NavigationStack`, inline title "Share a Walk", Cancel leading in the label colour. One scroll, every block on the 16pt page inset (the
date panel's rows keep the grouped row's own 16pt inside it): the
picture itself as the preview (4:5, 12pt radius, on `secondarySystemBackground`; DS4: what is
shown is what is sent), an inset-grouped section of compact From and To date rows (New York walk
days, the first walked day through today; From past To drags To along; label over picker at
accessibility sizes, where the system date button is as wide as its date and cannot wrap, so both
buttons take one text size, the largest whose widest date in the reader's locale fits the row, whatever
dates are picked; the row's trailing inset gives up points first, 16 to 8 to 4pt, #292: in English the
largest size on a 402pt phone, one step under it at 375pt, two at 320pt) with "Blocks count once across these days. Miles count walking on streets, repeats included." and, when
a day in range is an estimate, "Some of this is an estimate. Rides may be counted." in `.footnote`
`textMuted` under it, then the three consequence lines in `.subheadline` `.primary` (PR 2: "This
sends a picture and a link with the blocks you walked on these days, the dates, counts and
distance. No times of day.", "The map can show where your walks start and end.", "Anyone who gets
it can pass it on. It can't be taken back."). Share is `.borderedProminent`, `.controlSize(.large)`, full width,
in a bottom `safeAreaInset` on the same ground, moving to the end of the scroll when the pinned bar
would leave under 200pt to read (the intro sheet's rule). States: making the picture (first open,
each date change, a history change; 0.3 s after the last change) shows the last picture at 40%
under a spinner and "Making the picture…", Share disabled, dates and Cancel live; ready enables
Share; a snapshot that fails or takes over 5 s shows "The picture didn't come out. Try again."
`.primary` and a `.bordered` Retry in the picture's place; no walked block in range shows no
picture (the panel collapses, so the dates and the reason line lead) and "No blocks counted on these
days."; over 5,000 blocks, or a link over 2,000 characters (PR 2), the same, with "Too many blocks to share at once. Pick fewer days."; the reason line sits directly above the disabled Share (`.footnote`
`.primary`) and is its VoiceOver hint. The walk is frozen when its picture is made, and Share is
enabled only while the picture on show is for the current dates and history. Clear History closes
the form; a completed share closes it with no toast; a cancelled one leaves it as it was. Share
opens the system share sheet with three items, the picture (link metadata titled "Walk, Nov 3–9,
2026"), the text "38 blocks, 6 new, 2.1 miles. Nov 3–9, 2026." ("new" left out at zero) and the
walk's link (PR 2), all three from the picture's frozen walk; no picture means nothing is shared,
never the link alone; outside New York City the link is version 2 (`#2.`, its region first) and the
three items and three consequence lines are the same (#249 PR 3b; PR 3a's picture-only share is gone);
`walk_shared` is recorded only when the sheet completes. VoiceOver: the picture is one image, "Map
of the walk you're sharing.", valued "November 3 to November 9, 2026, 38 blocks, 6 new, 2.1
miles." with "estimate" when it applies; a failure and a disabled reason are announced; a ready
picture is announced (its value) only when it ends a making state while VoiceOver is on Share,
otherwise a new picture is not; after a completed share the form closes and focus returns to the
entry button that opened it, after a cancelled one to the form's Share; escape is Cancel. The picture's opacity swap is 0.25 s, the same under Reduce
Motion.

**Shared Walk sheet** (`SharedWalkSheet`, `SharedWalkScreen`, #177 PR 2): a walk link someone sent
you, opened from `RootView` only when nothing else is presented (it waits for onboarding, for any
open sheet, cover or alert, and then 0.5 s more; it comes before the Streets Walked intro, whose
1.5 s clock restarts after it closes; a second link replaces the content in place and refits the
map). `.large` only, opaque `systemGroupedBackground`, `NavigationStack`, inline title "Shared
Walk" with the dates as its subtitle ("Nov 3–9, 2026"), Done. The map is `WalkRunsMap` with the
`sharedWalk` violet as a solid line at every band and no user-location dot; past the run cap it
says "Zoom in to see the blocks.". Under it the day view's bar with the sender's counts from the
link: "38 blocks" with "6 new to them" in `textMuted` (omitted at zero) over "2.1 miles", then
`.footnote` `textMuted` lines 4pt apart: the estimate line, the coverage line ("32 of 38 blocks
shown. Update the app to see the rest." when this street file knows fewer blocks), and "This walk
isn't saved. Open the link to see it again.". States: street data loading shows the subtitle and
counts at once and "Loading the map…" on the map ground; failed keeps the counts and shows "The
street map didn't load. Try again." with Retry; offline draws the trail on the ground with no
failure copy; no block drawable, a newer link format and a damaged link show no map but Your
Walks' state list: one inset-grouped section with the line in `.body` `.primary` ("None of these
blocks can be shown yet. Update the app, then tap the link again.", "This walk needs a newer
version of the app. Update, then tap the link again.", "This link couldn't be opened. Ask them to
send it again."), and for the two update states a second section with one "Update" row in the
tint that opens the App Store page. VoiceOver: the map is one element, "Map of a shared walk.",
valued "November 3 to November 9, 2026, 38 blocks, 6 new to them, 2.1 miles." plus "estimate" and
"some blocks not shown" when they apply, with the place first outside New York City: the area walked ("Lancaster,
November 3, 2026, ..." for a walk in Lancaster, "Los Angeles County, ..." for one elsewhere in the
county or across both, #249 DS4.4, #251 PR C; in the Bay Area "San Francisco" or "Castro Valley" for a
walk only there, else "The Bay", #252 DS2.2; the subtitle reads "Lancaster · Nov 3, 2026"), the
same place in the share text, the link's title and the picture's value; a version 2 link
draws from its own region's street file, so a Lancaster walk shows on a phone that never walked
there, and a region this version does not know reads as a newer link format (#249 A5); a held sheet posts a screen change so VoiceOver starts at
the title; escape is Done. Nothing is saved and no location is asked for.

**Walk link fallback page** (`docs/walk/index.html`, #177 PR 2): what a phone without the app, or
on 1.0.0, opens. One column, max-width 560px, 24px inset, system font stack, `color-scheme: light
dark`, colours as CSS custom properties: the icon at 64px, "Someone shared a walk with you." at
28px weight 800, "It opens in My Bodegas on an iPhone." in #636366 / #98989F, a "Get My Bodegas"
capsule (#0A7A43 with white, dark #34C77B with black), a separator, "Already have it?" at 17px
weight 600, then "Update to the latest version." and "Then go back to the message and tap the link
again. If this opened inside another app, open the link in Safari.". No script, no motion, no walk
data. It may name the app; it is outside `AppCopy`.

**Shared picture** (`SharedWalkCard`, #177 PR 1, DS2, DS3): the one artifact strangers see, always
dark whatever the sender's appearance, Dynamic Type or Increase Contrast. 1080 x 1350 px PNG (360 x
450pt at 3x). On top the map, 360 x 342pt: an `MKMapSnapshotter` image with a dark trait
collection, the muted standard configuration with the wayfinding filter, flat, north-up, framed
with `WalkRunsMap`'s fitted region; every walked block as a solid line in the `walked` dark cyan
#5AE3FF, round caps and joins, 5pt when the fitted height is 2 km or less, else 3pt, every block
drawn (no run cap), clipped out of the map's bottom-leading 96 x 24pt where MapKit puts its
attribution (the live snapshot carries Apple's Maps logo there). Under it an opaque #1C1C1E band,
360 x 108pt, the lines stacked from the 16pt top inset, 16pt from the sides: "38 blocks" in the display register at 34pt, white, tabular digits; "6 new · 2.1
miles" at 17pt regular white ("new" left out at zero); the dates ("Nov 3–9, 2026") leading and "My
Bodegas" trailing at 17pt #98989F. With an estimated day a fourth #98989F line, "Some of this is an
estimate. Rides may be counted.", which wraps to two lines at 17pt, and the band grows by that
line's measured height to 149pt (the map, 360 x 301pt, gives up the height). No
card, radius, shadow, gradient or icon; nothing under 17pt. The app's name on the picture is a
recorded exception for this exported image only: #154 DS11 declined a wordmark on the app's map,
and that stands; the picture travels without a link in PR 1, so without the name it is anonymous.
`AppCopy` still never names the app; the name is a constant in `SharedWalkCard`.

**Recap tab** (`WalkRecapView`, #221 PR 1, design DS3 to DS5, DS7): Your Walks' third segment plays
a month of walking over its map. The month row lists every month with a walked day, oldest to the
current one, and opens on the most recent finished month with a new block, else the most recent
month with a walked day. One scroll on the sheet's opaque `systemGroupedBackground` at the 16pt
inset: the month row (Rewind's 44pt Deli Green `chevron.left` and `chevron.right`, disabled at the
ends with the system look, either side of "October 2026" or "December so far" in `.headline` with the
header trait); the picture, the recap frame's map only (below) at 360:424, full page width, 12pt
radius, on `secondarySystemBackground`, always dark while the sheet follows the phone, its height
capped so the month row, labels and play row stay on screen with it and never under 200pt (the page
scrolls when the screen leaves less), nothing drawn over it; the labels, title `.headline` over
detail `.subheadline` `.primary`, 4pt apart, monospaced digits, one line each reserved below
`.accessibility1` and two from it so Play never moves, every line wrapping to AX5 ("Before October" /
"0 new blocks"; "Oct 14" / "212 new blocks · 9 that day"; the totals "312 new blocks" / "22 days
walked · 1 bodega added"), the estimate line under them in `.footnote` `textMuted` for an estimated
month; the play row, a 44pt `play.fill` / `pause.fill` in the tint, then the system `Slider` with
one stop per step (a transport, not Rewind's calendar ruler). A month of N elapsed days has N + 1
steps, the start (before the month) and each day through the last (today for the current month);
the totals are a presentation, not a step, shown on opening, after a month change and when playback
ends. Play from the end starts at the start, from a paused middle resumes; dragging the slider
pauses; a tab switch pauses and keeps the position; play time is min(8, N + 1) seconds; steps swap
in place, no fade, no haptic, the same under Reduce Motion. States: the history states as the other
tabs show them; "Making the picture…" over the panel (the last picture at 40% after a month change);
"The picture didn't come out. Try again." with a `.bordered` Retry in the picture's place; a month
with walked days and no new block is a still with Play and the slider disabled and "No new blocks
this month. Nothing to play." in `.footnote` `.primary`. Compact height puts the picture leading at
the height the screen gives and the rest in a trailing column; accessibility sizes keep one column.
VoiceOver: the picture, labels and slider are one adjustable element, "Day", stepping one step and
pausing ("Before October, 0 new blocks"; "October 14, 212 new blocks, 9 that day"; "October 2026, 312
new blocks, 22 days walked, 1 bodega added"; ", estimate" at the end); Play is its own button,
"Play" / "Pause", hint "Plays the month."; the chevrons read "Previous Month" and "Next Month";
nothing is announced per day, the totals once when playback ends, a failure once.

**Recap frame** (`WalkRecapRenderer`, #221 eng E1, design DS1, DS2): the one renderer behind the
Recap tab's picture and the recap video's frames, always dark like the Shared picture and drawn in
its colours and type. The frame is 360 x 640pt at 3x (1080 x 1920 px): the map on top, 360 x 424pt,
an `MKMapSnapshotter` image made as the Shared picture's, framed on the month's walking (the fitted
region of every block walked in the month, widened to 360:424, blocks walked earlier drawn where
they fall); under it one fixed opaque #1C1C1E band, 360 x 216pt, the same for every month and frame.
Band lines from the 16pt top inset, 16pt from the sides: the running count of the month's new blocks
("212 new blocks") in the display register at 34pt white with tabular digits; at 17pt white "Before
October", "Oct 14 · 9 that day" or the totals; at 17pt #98989F the month ("October 2026", or the
current month's dates, "Dec 1–9, 2026", never "so far") leading and "My Bodegas" trailing; for an
estimated month "Some of this is an estimate. Rides may be counted." at 17pt #98989F. The band's
lower part stays empty for a platform's controls. On the map the blocks walked before the month and
on earlier days are the picture's solid #5AE3FF line (5pt when the fitted height is 2 km or less,
else 3pt) and the step's own new blocks the same cyan at double width on top, plain from the next
step and in the totals (Rewind's line-band rule: shape, never a second tone); a bodega the owner
added appears on its day as the app's resting pin at its normal size and stays; trail and pins keep
out of the bottom-leading 96 x 24pt attribution corner. No card, radius, shadow, gradient, icon,
fade or end card. The recap frame is a second exported medium: its count is a sixth display-register
surface and "My Bodegas" on it is the Shared picture's recorded exception, both for exported media
only; its type is fixed and ignores the sender's Dynamic Type, appearance and Increase Contrast. The
tab shows the map part only; the video (PR 2) writes the whole frame.

**Recap video and Share Video** (`WalkRecapVideo`, `WalkRecapVideoMaker`, `WalkRecapView+Share.swift`,
#221 PR 2, eng E10, E11, E15, E16, design DS3 items 5 and 6, DS5, DS7, DS8): the recap frame as a
video, the second exported medium after the Shared picture, under the same exception. H.264 `.mp4`,
1080 x 1920, 30 fps, no audio, tagged Rec. 709; min(8, N + 1) s of the month's steps, each the same
share, then 2 s holding the totals; always the whole month, wherever the thumb is. On the tab, after
the play row: four privacy lines in `.subheadline` `.primary`, 12pt apart ("The video shows the blocks
you walked this month and the day each one was new."; "Blocks you walked before show too, where
they're on the map." with "So do bodegas you added." only when the month has one; "Where you walk most
can show where you live."; Share a Walk's "Anyone who gets it can pass it on. It can't be taken
back."), then Share Video, `.borderedProminent`, `.controlSize(.large)`, full width, in a bottom
`safeAreaInset` on the sheet's ground, moving to the end of the scroll when the pinned bar would
leave under 200pt to read (in compact height it ends the trailing column). The picture's cap leaves
the pinned bar out of the height it keeps on screen, and the bar keeps one height in every state (its
status area reserves the tallest of its lines), so a render starting, failing or landing never
resizes the picture or moves the bar. Play Recap's autoplay never starts under a render, and Share
Video pauses one in progress. Directly above the button, in `.footnote`
`.primary`, the one line that applies: "No new blocks this month. Nothing to play." (the button
disabled, the line its VoiceOver hint) or "The video didn't come out. Try again." after a failed
render or the app leaving the foreground mid-render. Making the video pauses playback and disables
the chevrons, Play and the slider; the bar shows a linear determinate progress bar over "Making the
video…" and a full-width `.bordered` Cancel; Cancel, a month change, a new history version, signing
in or out, leaving the tab or closing the sheet ends it with no line. The finished file, "Walks,
October 2026.mp4" (the current month by its dates), goes to the system share sheet, whose header
reads the same; the tab stays as it was, no toast, and VoiceOver focus returns to Share Video; Clear
History closes the sheet. VoiceOver: Share Video's hint "Shares the whole month."; the failure line
is announced once; "Video ready." only when focus was on Cancel. Saving to Photos is the share
sheet's own Save Video, offered because the app carries the add-only Photos key; the app itself
never asks for Photos.

**Streets Walked intro sheet** (`StreetsWalkedIntroSheet`, #126): the intro's fourth page, delivered as a sheet the first time the map is quiet after onboarding (1.5 s after the gate holds, camera at rest, active scene, nothing presented, no first-add choreography, recording off, no history; once per device; reopened any time from the map's floating Streets Walked button while it shows its symbol face, no history and no recording, #213 PR 2, which retired the menu's "How Streets Walked Works"). `.large` only, opaque `systemBackground`, inline title "Streets Walked", Done. The onboarding page composition at the compact 16pt top inset: 44pt `figure.walk` in `.catPin` (the fourth spine symbol), headline in the display register (D5's fourth surface) with the header trait, body `.title3` `textMuted`, a `.headline` permission heading "Recording needs location set to Always.", the permission paragraph in `.primary` (consequence copy, #95 D8) chosen by authorization status (notDetermined, whenInUse, denied, restricted, always) or, while paused, the recorder problem's own line, then "It lives on the map, bottom corner. Recording is under Settings, the gear." in `textMuted` (#213 DS7); `VStack(spacing: 12)`, 24pt inset, 560 max width. On reopen the status line ("Recording is on." `textMuted`, or "Recording is paused. Your blocks stay." `.primary`) sits under the headline. Bottom `safeAreaInset` bar on the same opaque ground, `.controlSize(.large)`, 12pt apart: off → Start Recording (`.borderedProminent`) and Not Now (`.bordered`); off and restricted → Not Now; recording → none; paused for something Settings fixes → Open Settings (`.borderedProminent`); paused otherwise → none. Start Recording dismisses the sheet, then runs the Settings menu's exact path (#123 DS4). VoiceOver: symbol hidden; headline and permission heading are headers; order headline, status, paragraphs, buttons; each paragraph its own element; escape dismisses without starting; focus returns to the floating Streets Walked button after a manual close (the Settings gear when the button is hidden for room, #213 PR 3). Every text `fixedSize`, no caps, labels wrap; where the pinned bar would leave under 200pt of reading space (AX sizes in compact height) the bar moves to the end of the scroll. System sheet motion only. Swipe-down is Not Now.

**Walk history file** (#180, `MapScreenView+WalkHistoryFile.swift`, `MapScreenView+WalkHistoryImport.swift`,
`WalkHistoryImportSheet`, design DS1 to DS6, D1 to D14): the Settings menu (the Streets Walked menu until #213 PR 3) holds an untitled
section directly above Clear History: "Export History…", then "Import History…", no icons, labels
stored without the ellipsis and shown through `menuItemWithEllipsis`, hints "Saves your walks to a
file." and "Adds walks from a file.". Export is disabled with no history; Import is there with or
without history. While an export runs, an import reads, previews or saves, or a Clear deletes, Export,
Import and Clear History are disabled in every window. Export opens a centred alert (not a
confirmation dialog: iOS 26 anchors a dialog to its source, and from a closed menu item it landed off
to one side; owner, 2026-11-30), "Export
your walked history?" with "The file holds everywhere you walked and when, to the second. It isn't
locked. Anyone who gets it can read it. Save it to Files or AirDrop it. On the other phone, open
Settings and choose Import History." (plus "It comes as 2 files. Keep them together and import
each one." when the history comes as parts) and "Export History"; from 0.5 s into an export the
top bar's gear (`gearshape`, #213 PR 3; `figure.walk` before) pulses (none under Reduce Motion) and VoiceOver hears "Making the file.";
a failure is the alert "The file didn't come out." with Retry and Cancel; a completed or cancelled
share shows nothing. Clear History's confirmation is an alert for the same reason (titled "Delete your walked history?", or
"Delete walks in every region?" once two regions have walked blocks, #249 DS4.7) and gains a third action, "Export First", between Delete
History and Cancel: it closes the dialog and opens the export confirmation, never continues to the
delete, and is hidden while a transfer is busy. Import History… opens the system picker (single
selection); a `.mybodegas` file opened from Files, AirDrop or Mail reaches the same sheet. The Import
History sheet is a `StreetsSheet` case on the Account sheet's pattern: inset-grouped `Form`, inline
title "Import History", `.medium` and `.large` (`.large` only at accessibility sizes; the preview
rises to `.large`, so its warning is not under the button at the default text size, and saving returns
to `.medium`, #306), opaque
`systemGroupedBackground`, one state enum, 0.25 s opacity swaps. States: Reading ("Reading the
file…" from 0.5 s; Cancel); Preview (heading "Add walks from this file?" in `.headline`, the file's
name as a `textMuted` data line that wraps, the dates in `.body` as "Aug 16–Nov 19, 2026", "84 days of
recording" in `.subheadline` `textMuted` monospaced, never a point count; then, when they apply,
"Some of it is already on this phone. Only the rest is added.", "Part of the file couldn't be read.
The rest comes in." and "Days from a file show as estimates. This phone can't check them for rides.";
always "Only add a file of your own walks." in `.body` `.primary` (#203: import cannot tell whose
file it is), then "They mix into your blocks, days and counts. Taking them out again means clearing everything."
in `.subheadline` `.primary`; the footer "Walks recorded on two phones can count distance twice.";
Cancel leading, and Add Walks `.borderedProminent`, large, full width in a bottom `safeAreaInset`
while at least 200pt remain to read, else at the end of the scroll); Nothing new ("Nothing new in
this file." over "Every walk in it is already on this phone.", plus the skipped line; Done); one
`.primary` line with Done for no walks, nothing readable, a wrong or newer file, too large, a read
failure ("The file couldn't be read. Open it again."), "History was cleared, so nothing was added."
and the count failure; Saving ("Adding your walks…", the form disabled, no Done or Cancel, no
swipe-down, escape does nothing); Counting ("Your walks are in." over "Counting your blocks…",
with Close, not Done, while the count goes on, #306);
Done ("Your walks are in.", and with recording off "Recording is off on this phone." and a
`.bordered` Start Recording that closes the sheet and then runs the Settings menu's path; Show Your Walks
`.borderedProminent` swaps the sheet to Your Walks; Done; no auto-dismiss, toast, haptic, green or
checkmark); a failed save is the preview again with "Those walks didn't save. Try again." in
`.footnote` red under the action. Incoming files: a pushed detail is popped, then the import sheet
presents; Your Blocks, Your Walks and the intro are closed and
replaced by the import sheet; anything else presented (Add Bodega, photos, a review, Account,
sign-in, Filters, a dialog, a shared walk) keeps the file waiting until it closes; after onboarding
the import outranks the intro; a file opened while an import saves waits and comes after; a second
file over a preview returns the sheet to reading, with "Another file opened." and focus on the
reading row; another window taking the import over closes the first window's sheet without a word,
and a window that did not start it shows only the disabled menu items. After an import the next
count is shown as a first count in Your Blocks ("—", "Counting your blocks…") and Your Walks
("Finding your walks…"). VoiceOver: focus to the heading on the preview, to a failure line, to the
terminal line, and back to the Streets Walked item when the sheet closes; one announcement per
state change ("Reading the file.", "Adding your walks.", "Your walks are in. Counting your blocks.",
"Another file opened."); dates read spelled out ("August 16 to November 19, 2026"). Known limit (eng A11): two
phones that recorded the same walk merge into interleaved fixes, which can inflate that day's
distance; block masks are unaffected in practice, and the preview's footer says so.

**Section empty state** (DD9, amended by #95 D7): title `.subheadline` `textMuted`, body
`.footnote` `textMuted` (never `.tertiary`), 2pt
apart, leading, no symbol, inside the section's `VStack`.

**Buttons:** `.borderedProminent` for the one primary action on a surface, `.bordered` for
secondary and card actions, `.plain` red text for destructive. Disabled is the system 45%
opacity. No custom button shapes; no gradient fills.

**Forms and sheets:** system `Form`/`List` grouped style, `.navigationBarTitleDisplayMode(.inline)`.
Validation and failure lines are `.footnote` in red inside their section; consequence and
explanatory copy is `.primary` (#95 D8); system `Form` headers and footers stay `.secondary`
(#127 DS8). Sign-in presented from the add flow at `.medium` detent on `.regularMaterial`, as
is the #20 duplicate sheet.

**Settings menu** (`MapScreenView+SettingsMenu.swift`, `SettingsMenu`, #213 PR 3, design review
"Settings menu", eng R5): the Account menu and the Streets Walked menu merged into one top-bar
`Menu`, label "Settings", `gearshape` signed in or out. Native sections in this order:
[Your Account… / Sign In] · header "Streets Walked": [Show Blocks] · [Start Recording or Stop
Recording; while paused a "Recording Paused" section with Open Settings when Settings can fix it,
then Stop Recording] · [Milestone Notifications, only after the answer was no, the row was passed over or they were
turned off in Settings; it opens the app's notification settings, or the prompt when it was never raised (#280 DS10)] ·
[Export History…, Import History…] · [Clear History…, destructive] ·
[Show Intro Again] · [Share Usage and Diagnostics, Privacy Policy, version]. Show Blocks (the
walked-blocks toggle, "Show on Map" until #213 DS6) and Export are disabled with no history, Import
and Clear are not; the busy-state disabling, confirmations and export pulse are the history file's. With Streets
Walked unavailable only the account and app sections remain. How Streets Walked Works, Your Blocks
and Your Walks are in no menu. `MapScreenView` renders the gear; `BrowseView` injects the account
and app sections (`SettingsAccountSections`) and owns their sheets; a closed Sign In or Account
sheet, or the import sheet, returns VoiceOver focus to the gear.

**Account sheet** (`AccountView`, #127 DS1 to DS7): opened by "Your Account…" (signed in; Sign
In otherwise), alone in the Settings menu's first section (the Account menu's until #213 PR 3). The
account and app sections are the same signed in or out (#147 DS2): [Your Account… / Sign In],
[Show Intro Again], [Share Usage and Diagnostics, Privacy Policy, version]. The version row (#191) is a disabled `Button` reading
"Version 1.1.0 (4)" from the bundle, which the menu draws dimmed and untappable as quiet
metadata; VoiceOver hears "Version 1.1.0, build 4". The sharing switch is a native `Toggle`
(a checkmark item, DS6), on by default and per device; flipping it closes the menu and nothing else happens, no
confirmation, toast or delay (DS7); Privacy Policy (a `Link`) sits directly under it as its
explanation. `[.medium, .large]`, `.large` only at accessibility sizes,
opaque `systemGroupedBackground`, inset-grouped `Form`, inline title "Account", Done. Idle:
Section A is a plain label-colored Sign Out row with the system footer "Signed in with Apple."
(DEBUG: the test account's raw email); Section B is the consequence line (`.subheadline`
`.primary`: reviews, photos and flags go, bodegas stay with no link, walked blocks stay on the
phone) over Delete Account (`role: .destructive`, red plain text), a failure line `.footnote`
red under it; Section C is the Privacy Policy link in the tint. One enum-driven confirmation
dialog serves Sign Out ("Sign out of your account?") and Delete ("Delete your account?", what
goes and what stays, "This can't be undone.", plus "You'll confirm with Apple first." for an
Apple user). Apple step: Section B becomes a `.headline` "Delete Account" heading (header
trait) over "Confirm with Apple to delete your account. Deletion starts right after.", the
`.continue` Apple button as its own 44pt row (black in light, white in dark, also on the
sign-in sheet), "Apple couldn't confirm it's you. Try again." under it on a non-cancel error,
then a plain Cancel; A and C disabled, Done is Cancel, Apple's own cancel keeps the step. The
swap is a 0.25s ease-in-out opacity, the same under Reduce Motion. Deleting: one row, spinner
and "Deleting your account…", the form disabled, Done hidden, no swipe-down, announcement
"Deleting your account.". Deleted: one `.primary` line, "Your account is gone." (or "… A few
photos may take a while to disappear." after a `202 cleanup_pending`), Done the only control,
no auto-dismiss. Failures (DS6): before the account is deleted, "Your account wasn't deleted.
Try again." (Apple mismatch: "Apple didn't confirm this account. Try again."); no answer,
"Couldn't reach the server. Tap Delete Account to try again."; a 401, "Sign in again, then
delete.". VoiceOver: focus goes to the step heading, a failure line, the terminal line, and back
to the Settings gear (the Account toolbar item until #213 PR 3) after any dismissal; escape is Cancel before submission and nothing
while deleting. Every text `fixedSize`, rows 44pt.

**Tips** (`AddBodegaTip`, placement tip, `FormTip`; `DistancesTip` left with the List in #213): `BodegaTipStyle` renders no background when inline in
the card; the card supplies the material. Inline on an opaque container (the add form's
first row) the message is `textMuted` (`onOpaqueSurface`, #95 D6);
on the card and in the popover it is `.primary` (#95 D11). The popover and the form's row keep their close; the map
card's tip is flicked away like the other cards and has a close only where it scrolls (#313).

## Do's and Don'ts

- Do: take every string from `AppCopy`; new copy gets a case and passes the voice test.
- Do: use Dynamic Type text styles; cap only the pin label, the floating Streets Walked button's
  text (`.xxLarge`, the second with the large-content viewer, #213 DS1) and Rewind's ruler labels
  (`.xxLarge`, #220 DS4.7).
- Do: keep one floating object in the map's bottom slot; use the precedence list. The floating
  buttons move clear of it (beside or 12pt above, #213 DS8) and are never a second card.
- Do: send a message in the bottom slot away with a flick down, and show its grabber. Keep a labelled close for a
  control that ends a mode, and a visible Dismiss for a message that has to scroll (#313).
- Do: give every object with mass a spring and every content swap a 0.25s ease-in-out.
- Do: read `accessibilityReduceMotion` and degrade to fades; keep the camera pan.
- Don't: use Deli Green for anything but controls and bodega pins, or any color for status.
- Don't: put the display register on body, lists, card bodies, or labels.
- Don't: nest a card in a card, add a colored edge to a card, or center a title.
- Don't: apply glass to content or material to controls; don't frost whole pages.
- Don't: add emoji, illustrations, confetti, badges, or a second mascot moment; the cat is sparing. One
  exception (#280 DS2): a big milestone's medal and its coins, on the milestone screen and its picture, after a
  tap; and one place more (#307, owner): the medal waiting on the map, with no coins. Another (#297 DS15, owner): a
  neighborhood's badge, its own shape, on the Neighborhoods screen and on that neighborhood's. And (#323 DS14, owner):
  the badges of the trophy case and, one each, of its milestones' own screens. No medal, coin or count badge anywhere
  else.
- Don't: put an x on a message that fits its card, or a grabber on a card that stays (#313).
- Don't: show a raw error string; use the voice (`emptyLoadFailedBody`) and a Retry.

## Motion

- **Approach:** intentional. Motion explains where an object came from or that it has mass.
- **Easing:** springs for objects (pin drop `spring(duration: 0.5, bounce: 0.35)`, cat entrance
  `spring(duration: 0.4, bounce: 0.3)`); `easeInOut` for content and pages (slot 0.25s, page
  advance 0.3s, onboarding exit 0.35s); `easeOut` 0.15 to 0.2s for small state flips.
- **Duration:** micro 0.15s, short 0.25s, medium 0.3 to 0.4s, long 0.5 to 0.6s (camera pans);
  camera flights over three zoom levels 0.9s.
- **Rewind (#220 DS2, DS4.6):** the rail button flips to and from its selected look over 0.15s
  ease-out; the ruler snaps to the day under the needle over 0.15s ease-out on release and on a
  chevron step; both instant under Reduce Motion. The map's layer swaps in place with no fade, at the
  next camera rest if a day changes mid-glide.
- **Locate Me (#84, #156; a floating glass button at the map's bottom-trailing corner since #213 PR
  2, `{components.map-floating-buttons}`, same symbol, pulse, action and label; "the toolbar
  symbol" below is that button's):** a precise fix (100 m or better) flies the camera to the block-zoom
  camera (`BodegaMapViewModel.blockZoomCamera`): `blockZoomCameraDistance` 420 m, heading kept,
  pitched 55°, centred about 74 m screen-down of the fix like Show on Map's so the dot lands in
  the upper half (26% from the map's top on the iPhone 17 Pro simulator; a level landing uses
  0.4 of the offset, about 30 m, and lands at 33%, `landingOffsetScale`); the pitch rides the
  same flight. Level equivalent about 173 m of visible height
  (420 × the level ratio 0.412 measured on the iPhone 17 Pro simulator), block zoom with margin.
  Heading kept means the first landing faces north, not the walking direction: a choice, not a
  gap. The landing is level (420 m, pitch 0) under Reduce Motion (the pan stays, the tilt does
  not; the pitch toggle is the explicit 3D action, #156 DS5), in the compact vertical size class
  (landscape phones, DS8), and while the user's own level holds (DS6, below). `easeInOut`
  0.9s when the flight zooms in more than three levels (a ratio of 8) or moves more than 2 km,
  0.6s otherwise. A re-tap on the landed camera (centre and distance within 1 m, pitch within
  0.5°) fetches at once with the settle's data region; a hand-levelled map is not landed, so
  the tap re-pitches it unless the user's level holds. A precise fix kept from the last 60s lands at once; otherwise the toolbar
  symbol pulses while the fix is awaited (no spinner). The landing is one-shot: the camera does not follow the user afterwards and a
  second tap re-centres (probe P1: handing over to `.userLocation` at the landing's settle made
  MapKit re-zoom to its own follow distance, 2,425 m of visible height, so the handover was
  dropped and the toolbar symbol has no follow state). Without a precise fix (coarse or no
  location), Locate Me lands where MapKit lands it, `.userLocation` at its zoom with the accuracy
  halo, level (#156 DS9: `.userLocation` keeps the current pitch, so a pitched map is levelled in
  place first and handed over 0.15s later), with a level 420 m camera over the settled centre as
  MapKit's fallback; no hint (#84 D1). A fix older than
  10 minutes never lands block zoom. A result that comes back after a pan (the centre moved over
  20 m; rotation and layout settles do not count), a newer tap, a pushed detail or a
  change of placement is dropped, and the pulse stops. Ignored during the first add's drop and
  card. The `.nearby` radius keeps its 200 m floor, so an empty block shows noneOnBlock; the
  nearby fetch waits for the landing's settle, so the bottom card changes once.
- **Show on Map (#150, #156):** the same block-zoom camera as Locate Me (420 m, heading kept,
  55° or level by the same rule), centred `AddCompletionCoordinator.cameraCenter(for:heading:)`:
  about 74 m along the bearing heading + 180° (about 30 m on a level landing), screen-down at any
  rotation, so the pin sits in the upper half clear of the bottom card (26% pitched at headings 0
  and 90, 33% level, on the iPhone 17 Pro simulator). No flight when the settled camera is already there:
  centre within `spotlightCentreToleranceMeters` (30 m), distance within 10%, pitch within 5°
  (#156 eng D6); otherwise Locate Me's duration rule.
- **The user's level (#156 DS6):** levelling a pitched map by hand (the pitch toggle or two
  fingers) holds for the session: both landings then fly level until a settle arrives pitched
  again (the toggle or a hand tilt). App writes that level the map (the add flow's region write,
  the no-fix fallback, a level landing) never count as the user's. A fresh launch lands pitched.
- **Cluster zoom (#156):** a cluster tap halves the settled camera distance, never under 420 m
  and never farther than before (closer than 420 m it recentres), keeping pitch and heading; it
  never levels a tilt. Unanimated, as before.
- **The add flow** stays a level, north-up region write (#156 spec D2): from a pitched camera
  the map levels during the 0.6s pan, accepted.
- **The one authored moment:** the first add. Sheet closes, camera settles, pin drops with a
  spring and a success haptic; at +0.6s the first-add card rises; if the bodega has a cat, the
  cat enters from +24pt with a spring and bounces once; the card auto-dismisses after 8s (never
  under VoiceOver). `AddCompletionCoordinator` owns the clock.
- **The second authored moment (#280 DS2, DS3):** a big milestone's celebration, once per milestone and only
  from a tap; never on launch, on foreground or by itself. `MilestoneMotion` is its clock, a pure function of
  time. For a share of a place, lights on: the blocks light outward from the first one walked while the
  counter climbs, about 2.8s (past 1,000 blocks an even sample is drawn). The counter is the board's size, 0.26
  of the width at every text size, on a `systemBackground` plate over the map's lower edge, just above the name.
  Landscape on an iPhone has no lights, the medal only; turned there mid-lights, the medal comes at once.
  Before any play the screen holds for the place's blocks, up to 5s, then for its map, up to 2s more: the name
  shows at once, over the region's map after 0.3s and then the place's own, unlit. Without the blocks the medal
  plays alone; a map that fails is asked for again once, and again on return to the app. From 0.7s into a hold a
  close (`xmark`, "Dismiss") stands top trailing: it leaves without marking the milestone celebrated. Then the medal spins three turns and lands at +1.1s with a haptic and 130 coins in its own metal,
  rays open, and the count, date and buttons rise by +1.85s. It lands large, 0.54 of the width, over the dimmed
  map, then settles to its place under it as the dim lifts. `MilestonePlayback` marks it seen when it reaches rest
  with the app in front throughout, or when a tap skips to rest; left midway, it starts over on return. Opened again it is at rest. Under Reduce Motion and VoiceOver it starts at rest: lit map, medal
  and words, no spin, wave, counter or coins, and the one haptic. Under Reduce Motion the screen cross-fades in and
  out (0.25s) in place of the cover's slide.
- **The milestone medal on the map (#307):** values live in `MilestoneMedalMotion` and `BottomSlotFlick`. 0.3s
  after the slot is its own and nothing covers the map (else it waits), it drops 140pt with a spring (response 0.45,
  damping 0.55: one bounce), fading in over 0.1s, with one light haptic as it first lands; a fan drops back medal
  first, 0.08s apart; the label slides out from under it at +0.5s (0.2s `easeOut`). At rest, once, it dips 12pt and
  returns (0.4s), the hint at the flick. Pressed, the medal is at 0.96. A drag moves medal, rays and label as one,
  down with the finger, up and sideways a fifth of it and 12pt at most, at 0.6 opacity past 40pt; let go there, or
  still going past 120pt, it falls off the bottom edge (0.2s `easeIn`) and is seen from the moment of release; else it
  springs back (0.3, damping 0.8). An interrupted drag resets. A tap swells it to 1.15 as it fades (0.15s). Another
  occupant of the slot takes it down with the slot's 0.25s, and it comes back with a fade: no drop, dip or haptic. Its
  rays turn once in 20s, only with the map in front, and stand still under Reduce Motion and in Low Power Mode. Under
  Reduce Motion it fades in at rest and out (0.2s), with no dip.
- **A bottom card sent away (#313):** the medal's flick, one rule in `BottomSlotFlick`. A drag of 8pt or more moves the
  whole card (material, shadow, words and grabber), down with the finger, up and sideways a fifth of it and 12pt at
  most; past 40pt it is at 0.6 opacity (0.15s `easeOut`), and full again if dragged back. Let go past 40pt, or still
  going past 120pt, it falls off the bottom edge (0.2s `easeIn`) and is dismissed from the moment of release, so the
  next occupant enters and the floating buttons settle with the slot's own 0.25s while it falls; it takes no touch on
  the way. Else, or when interrupted, it springs back (0.3, damping 0.8). The floating buttons do not follow the drag.
  The first such card of a launch, 1.2s after it comes to rest with nothing over the map, dips 12pt and returns (0.4s),
  once; not while it is touched. No haptic. Under Reduce Motion it fades out in place (0.2s), comes back over 0.2s
  `easeOut`, and never dips.
- **Reduce Motion:** pin fades in at rest (0.2s), cat appears in place, no breathe, onboarding
  exit opacity only, camera pan stays, the landings' tilt does not (they land level, #156 DS5). Bottom slot fades in place (map card and placement card,
  0.25s), held pin keeps its stroke and label without the scale, crosshair fades in (0.2s).
- **Transitions (#23):** the map stays mounted through every presentation; it is never rebuilt.
  Values live in `BrowseMotion`. (The List tab's slide and the Map/List switch's toolbar motion left
  with the List in #213.)
  - Browse toolbar (`{components.browse-toolbar}`): the toolbar never animates on its own; every
    control stays in it at every width. Left to right: `{components.browse-toolbar.order}`. Locate
    Me is not in it since #213 PR 2: it floats at the map's corner (`{components.map-floating-buttons}`).
  - Placement: the crosshair lands with the pin's spring (0.5s, bounce 0.35, from 0.6 scale) and
    the card enters through the bottom slot (move with opacity, 0.25s ease-in-out); the tip
    appears at +0.3s. Leaving: tip dismissed, card leaves through the slot, crosshair fades 0.15s.
  - Pin to detail (measured on the iPhone 17 Pro simulator, iOS 26): the tapped pin takes its
    selected look (0.15s `easeOut`) and rests 0.10s: hold 0.25s, then the detail is pushed with
    the system zoom from the pin (about 0.5s); the duplicate prompt's match keeps the standard push. Back or a
    completed swipe shrinks the detail into the pin (zoom pop about 0.3s, median of three
    back-button recordings); the pin releases 0.1s after the pop, `releaseSeconds = 0.4` (pop +
    0.1s, rounded to 0.05s). The detail's spinner waits 0.5s, so the page grows out of the pin
    with its content. Under Reduce Motion the system zoom becomes a crossfade.
  - No haptic on pin tap; the app has three haptics, the first add's, the milestone screen's medal landing (#280)
    and the map medal's first landing, a light one (#307).
- **Photos (#107):** values live in `PhotoMotion`. Viewer controls 0.2s `easeOut`, opacity only;
  upload row status 0.15s `easeOut`; caption band expand 0.25s `easeInOut`; new gallery thumbnails
  0.25s `easeInOut`. Under Reduce Motion everything is opacity only (the caption band expands
  instantly) and the thumbnail zoom becomes a crossfade.

## Follow-ups

- #66 (done 2026-10-20): `AccentColor` asset set to #0A7A43 / #34C77B; `Font.display` applied
  on the three surfaces; toggle sections tinted.
- Ideas from the independent proposals, filed as issues: #67 names at block zoom (adopted
  2026-10-21 as DD3 capsule labels, not the proposed name plates; see the Decisions Log), and #68
  distances in blocks in the voice ("Closest is 2 blocks"; list rows
  and the detail header adopted 2026-10-21, the rows now in the Filters sheet's search results
  since #213; the map result line is still an idea).

## Decisions Log
| Date | Decision | Rationale |
|------|----------|-----------|
| 2026-10-19 | DD1 to DD16 visual contract (onboarding page, pin, card, colors, slot transition, Reduce Motion, VoiceOver, Dynamic Type) | `/plan-design-review` of the voice and first-run spec; owner accepted all 16 (comments on #21/#22/#24/#25) |
| 2026-10-20 | Aesthetic: signage on the system shell; system face; restrained color; map as poster | `/design-consultation`; three independent proposals converged on the shell |
| 2026-10-20 | D4 app tint = Deli Green #0A7A43 / #34C77B, never status | NYC-specific, clear of all data colors, passes contrast; system blue reads as Apple Maps |
| 2026-10-20 | D5 display register: SF Pro heavy condensed on onboarding titles, first-add card title, detail name; amends DD1 weight/width | Awning lettering natively with Dynamic Type intact; two proposals converged on it |
| 2026-10-20 | D6 onboarding keeps DD1's opaque system background | The memorable thing is the data on the map; a saturated opener sets an expectation the quiet app does not keep |
| 2026-10-20 | catPin stays systemOrange with a white glyph; stars stay yellow | Glyph already encodes cat vs non-cat; color is redundant encoding |
| 2026-10-20 | iOS 26: Liquid Glass for controls, material for floating content, opaque pages | HIG layering; text over a busy map needs a material surface |
| 2026-10-20 | #66: `.tint(.accentColor)` on the toggle sections, no root tint; glass toolbar buttons keep the label color; Map `.tint(.blue)` keeps the location dot blue | iOS switches ignore AccentColor; a root tint colored every ProgressView, and label-colored glass buttons are the iOS 26 default and keep the chrome quiet |
| 2026-10-20 | #23 T2: the List tab is an opaque page that slides up over an always-mounted map (0.3s, move only; 0.25s fade under Reduce Motion or Prefer Cross-Fade); a page, not a sheet | PRD §8: the map never goes away; the camera and tiles are identical on return, and an opaque page never ghosts the map |
| 2026-10-20 | #23 T3: the placement bar becomes a floating card in the bottom slot (card chrome, title in voice, Cancel bordered), the crosshair centred in the uncovered band | A safe-area inset moved every pin on entry and exit; a strip cannot clear the attribution row; the card family already owns the slot |
| 2026-10-20 | #23 design review: pin hold 0.25s, no tap haptic, slot and crosshair fade under Reduce Motion, list leaves before placement arrives, the one material-under-controls exception for the placement card | Design review 2A to 18A, owner accepted all; the placement card is a task panel, so its buttons stay native controls on material |
| 2026-10-20 | #23: every bottom-slot card (map card, first-add card, placement card) carries the radius 2 / y 1 shadow from `MapBottomCardChrome` | Elevation already specified it; the #58 cards shipped without it |
| 2026-10-21 | #68 spec D1 to D4: distance on list rows and the detail header; a block is a street block at 20 to the mile, rounded to the nearest whole block, "Around the corner" when it rounds to zero; position read only when When-In-Use is already granted, never prompted from the list or detail; a fourth copy kind, `.value`, and a full sentence in the header | New Yorkers measure in blocks; the voice goes into the numbers on the two Read surfaces that already exist, with no new map chrome |
| 2026-10-21 | #68 eng D5 to D12: tests in `BlockDistanceTests` (no `CoordinateTests`); `UserLocationProvider` owns the fix; one explicit row VoiceOver label; regression contract (no permission renders as before); foreground refresh; fixes carry accuracy and coarse fixes (over 100 m) are hidden; a kept fix expires after 10 minutes; straight-line distance, documented | `/plan-eng-review` plus a Codex outside voice; owner accepted all |
| 2026-10-21 | #68 design D1 to D7: trailing value when the whole row fits, else stacked; reserved slot with a 0.2s opacity fade; "Around the corner" needs a fix accurate to 50 m; one-time inline Distances tip; "miles" spelled out with no ".0" and singular at 1; 20 blocks before miles | `/plan-design-review` with two outside voices; owner accepted all. Late arrival must not move rows, and a ten-block cap put most of a city-wide list in miles |
| 2026-10-21 | #67 spec D1 to D2: at block zoom every pin shows the existing DD3 capsule label with overlap avoidance, and the circle stays; the display-register name plates were not adopted; block zoom is a zoom threshold only (visible height 400 m), greedy placement, priority then north first, no pin-count rule | D5 keeps the display register to three surfaces; a pin-count rule blinks when the 13th pin pans in |
| 2026-10-21 | #67 eng D1 to D3 and F1 to F3: data and priority refreshes wait for the camera to settle; label widths and heights are measured with the font (cached per name and text size), not estimated; only items within half a span of the visible region take part; the held stand-in is an item; fixtures isolate the label-label rule; the pan guarantee holds for uniform screen translations only (pitch may change spacing) | `/plan-eng-review` plus a Codex outside voice; owner accepted all. The 8pt-per-character figure was not an upper bound |
| 2026-10-21 | #67 design D1 to D11: Apple's commercial POIs hidden and the location dot an obstacle; hysteresis 400/440 m; truncation by width (160pt) for every label; visible height measured from the screen, so heading does not change it; the `.xxLarge` cap kept with the List tab as the scaling surface; contrast gate with `.thickMaterial` as the pre-approved fallback; one label style, the priority label alone lifted by the small shadow; obstacles are the drawn circles (32pt, 36pt held or dropping, 24pt location dot), and the 4pt clearance applies between labels only; a pinch clears labels; the first add labels only the dropping pin | `/plan-design-review` with two outside voices; owner accepted all. Two bodegas across a street lost both labels to the 44pt hit square. D1 refined in QA: the location-dot obstacle shrunk from 44pt to the drawn 24pt dot after QA found a user standing on a pin lost both labels |
| 2026-10-21 | #81 spec D1 to D2: the list is nearest first by default whenever a usable fix exists and newest first otherwise, with a List Order picker (Nearest First / Newest First) in the Filters sheet, remembered across launches; the nearest order is pinned to the fix in hand at List tab entry, re-sorts once if the first usable fix lands after the page is up, and otherwise never reorders under the finger | #68 put the deciding number on every row and then ignored it; the toolbar has no room for a sort control at accessibility sizes |
| 2026-10-21 | #81 eng R1 to R4 and F1: only a fix at most 10 minutes old is pinned; the pin runs on tab entry, the first attach and an order change, never on a re-appearance; the 1,000-row `fetchAll` cap documented with a TODO; the sheet footer keys on the pinned fix, not on whether a fix exists; newest first is insertion order (local additions in front) | `/plan-eng-review` plus a Codex outside voice; owner accepted all. A stale kept fix must not anchor a visit, and the root view re-appears after every pop |
| 2026-10-21 | #81 design D1 to D7: List Order sits after Must Have; the footer by state with no Settings nudge; VoiceOver hears the automatic re-sort; a 0.25s cross-fade applied at scroll rest, no animation inside the page slide; Clear Filters, `.large` at accessibility sizes, tinted checkmarks; "Sorted from where you opened the list." while nearest is active; an order change in the sheet scrolls to the top | `/plan-design-review` with two outside voices; owner accepted all. Rows sliding under a reading finger are worse than a fade; Locate Me is a dead tap for denied users |
| 2026-10-21 | #84 spec D3: Locate Me lands at block zoom (about 350 m visible height; `locateMeCameraDistance` 850 m measured 350.2 m); the follow handover was dropped by probe P1 (MapKit re-zoomed to 2,425 m on it), so the landing is one-shot and a second tap re-centres | #67's labels never showed on the hero tap, which landed at 2,424 m; `MapCameraPosition` cannot follow at a chosen distance |
| 2026-10-21 | #84 eng R1 to R4: a late Locate Me result is dropped after a newer tap, a settle, the List tab or a change of placement; only a precise fix (100 m or better) lands block zoom, else MapKit's `.userLocation`; R2 (scene-inactive event) belongs to the peek, which did not ship; R4's landing check went with the handover | `/plan-eng-review` plus a Codex outside voice; owner accepted all |
| 2026-10-21 | #84 design D1, D3, D5 to D8: a precise fix kept from the last 60s lands at once, else the symbol pulses while waiting; noneOnBlock card at block zoom; D5's follow glyph fell away with the handover; Locate Me ignored during the first add; Near Me lands one-shot; 0.9s flights over three zoom levels or 2 km, 0.6s otherwise | `/plan-design-review` with two outside voices; owner accepted all |
| 2026-10-21 | #84 spec D4 (long-press peek) not shipped: probe P2 check (e) failed with both gesture forms. With `.onLongPressGesture` on the pin MapKit still reported the touch as a selection about 0.1s into the press, so the pin held and the detail pushed under the finger; with `.simultaneousGesture(LongPressGesture)` the press peeked cleanly but MapKit stopped seeing quick taps at all (check (a)). DD3's recovery stays the tap; #84 stays open for the peek | Design D4's stop rule; a UIKit long-press recognizer hit-testing annotation points is the remaining route, a separate decision |
| 2026-10-21 | #84 long-press peek shelved (owner D10). Probe P4 tried the single-owner route (D5: no `selection:`, no `.tag`, annotation gestures own the tap). Taps, cluster zoom and VoiceOver buttons worked, but no SwiftUI long press both recognises inside an annotation and lets a pan that starts on a pin move the map: `.onLongPressGesture` never fired, and the `simultaneousGesture` forms blocked the pan (0/9). The window-observer route was rejected in eng review (a MapKit selection carries no touch identity). DD3 recovery stays the tap or a zoom; main keeps MapKit selection | Evidence under `~/.gstack/projects/yukichikawada-BodegasNYC/qa/84-peek-probe/` (P2, `p4/`); reopen only with a UIKit route that keeps map pans |
| 2026-10-21 | #95 design D6 to D9 and D11: a `textMuted` asset (#636366 / #98989F, Increase Contrast #545458 / #AEAEB2) for muted text on opaque surfaces, a scoped exception to the system-neutrals rule; `.tertiary` never on text (empty-state bodies `textMuted`, the duplicate footnote `.primary`, page dots `.secondary` (3:1 non-text, kept a step lighter than the current dot), the decorative chevron kept); error and consequence copy `.primary`, the onboarding body `textMuted`, system `Form` headers and footers keep `.secondary`; data points carry presence by shape plus contrast (absent: struck-through caption in `textMuted`, no opacity; none of the five symbols has a `.slash` variant); inline tips on opaque rows take `textMuted`. D11 (owner): body text on material (map card bodies, tip messages on the card and in the popover, the sign-in and duplicate sheet bodies) is `.primary`, as in iOS notification banners, titles keep `.headline`, symbols on material stay `.secondary`, and the materials stay `.regularMaterial` (`.thickMaterial` is not used) | `/plan-design-review` with a Codex design voice and an independent Claude pass; owner accepted all. Flattened `secondaryLabel` measured 3.44:1 on white and 3.29:1 on grouped, `.tertiary` 1.74:1, under WCAG AA for body text. D11: live, vibrant `.secondary` on material held 3.3 to 4.0:1 in light on both regular and thick material, so thickening could not meet the 4.5:1 gate |
| 2026-10-23 | #107 design D3: the photo viewer is always dark, as in Photos; semantic `.primary`/`.secondary` on the dark `systemBackground`, no `.white` literals. Its counter is a centered principal toolbar item, an exception to the leading-alignment rule | `/plan-design-review` with two outside voices; owner accepted all. A bright photo on a light ground loses its edges, and every photo app the user knows is dark here |
| 2026-10-23 | #108 walked blocks replace the raw GPS trace: fixes are map-matched to CSCL street blocks (walked at 6 of 10 tenths), drawn in a new `walked` indigo (#5856D6 / #7D7AFF, Increase Contrast slots; "Indigo is walked blocks and only walked blocks"), above roads and under labels and pins, 8/5/3/2pt by visible height with 10% hysteresis, hidden past 1,000 runs (2,000 lowered after the R3 device check, where 1,087 to 2,000 runs hitched) with "Zoom in to see your blocks.", changes at camera rest with a 0.2s fade (none under Reduce Motion) (fade dropped in #113). Menu: Show on Map, Start/Stop Recording, Clear History… with "Delete your walked history?"; Motion & Fitness asked once after Start Recording; no one-time announcement (D9 declined). The Your Blocks sheet followed in PR 2 (next row) | `/plan-design-review` D1 to D11 with two outside voices; owner accepted all but D9. The orange trace broke the cat-only rule and read as noise; indigo is clear of red, orange, yellow and Deli Green |
| 2026-10-23 | #108 PR 2 Your Blocks sheet (D5 to D8, D11): first in the Streets Walked menu with the hint "Shows blocks walked in each borough."; an inset-grouped list, New York City then the five boroughs, name over a `textMuted` count with the percent trailing, rounded down with "<1%" under one; no progress bars, no display register; states failure > counting > zero, a first count shows "—" and "Counting your blocks…" after 0.5s, a recount keeps the last counts; an Allow Motion Access row for people already recording, Open Settings after a denial; one VoiceOver element per row | `/plan-design-review` D7, D8, D11, owner accepted. The sheet is the accessible equivalent of the overlay; a percent of a borough is honest only as a number, and bars would make 1% look like nothing |
| 2026-10-23 | #113 item 1: walked runs enter at the view + 25% and, once drawn, stay until they leave the view + 75%; the over-cap decision is still counted on the + 25% set, and kept runs fill only the room under 1,000, farthest dropped first | The #110 device trace put a 167 ms settle hitch in MapKit's overlay add/remove, scaling with the lines changed; a replayed pan session over the 5,000-block seed swaps fewer lines per settle (numbers in the PR). Not yet confirmed on device. **Reverted the same day**: a same-driver device A/B showed no fewer hitches and 15–25% more overlay time per settle (next row) |
| 2026-10-23 | #113 item 1 reverted (#115 backed out): walked runs are again drawn only while they meet the view + 25% | Device A/B on the iPhone 17 Pro Max (Release, 5,000-block seed, scripted pans): main with #115 had 15 and 16 hitches, longest 167–200 ms, 58–62 ms overlay add/remove per settle; the commit before it had 15 and 20 hitches, longest 117–133 ms, about 50 ms per settle. Cost tracks lines drawn, and #115 drew about 29% more |
| 2026-10-23 | #113 item 5: when the first count of a launch fails and its one automatic retry fails too, Your Blocks shows "Your blocks couldn't be counted. Your walks are still saved." in `.primary`, in the street-map failure's place (both sections replaced; reopening the sheet counts again); a Clear History during the first count ends on the zero state; a failed recount keeps the last counts | D8 had no state for a count that fails: the sheet said "Counting your blocks…" until it was reopened. Zero was not an option, because with history it would be false and without a count there are no totals; one line in the existing failure layout is the least new UI |
| 2026-10-23 | #113 D10 fade dropped: walked-block changes swap in place at camera rest, no 0.2s fade, and Reduce Motion needs nothing special; mid-gesture writes and unchanged writes are still skipped | MapKit does not animate `MapPolyline` changes; verified on simulator in #113 (an `easeOut(0.2)` transaction around the write landed within one frame for Show on Map, data changes and the first count) |
| 2026-10-23 | #113 map-height wording: "visible height" (the 400 m / 2 km / 8 km width bands, #67's 400/440 m block zoom, Locate Me's 350 m) means the app's `visibleHeightMeters`, the ground distance across the Map's laid-out frame, measured at about 0.75 of the full screen's height on the iPhone 17 Pro simulator (iOS 26.5, #113 QA; varies with device and safe areas), where an 850 m camera ≈ 350 m measure ≈ 480 m of street on a full screen; no threshold changed | Simulator QA in #113 found the gap; the bands are internally consistent and were tuned on this measure, so the owner kept the numbers and fixed the wording rather than rescale |
| 2026-10-28 | #123 recording paused: Streets Walked recording is off, recording, or paused for one problem (restricted > denied > servicesOff > preciseOff > needsAlways; a failed save shows a card but keeps recording). The problem is a `MapBottomCard` state under first-add and over every other card, with DS6's symbols and copy (the denied body says "this app", since copy never names the app); the yellow footnote `TrackingErrorBanner` is gone. While paused the menu has a "Recording Paused" section with Open Settings above Stop Recording, Your Blocks says "Recording is paused. Your blocks stay." with Open Settings, and "No streets yet." stays away. Start Recording never jumps to Settings: any answer but Always saves the intent and shows the card, and granting Always later starts recording on return. Closing the card hides it for that problem until it changes or the next cold launch. VoiceOver hears the title when a problem appears and "Recording again." on resume | `/plan-design-review` DS1 to DS7 with two outside voices; owner accepted all. One slot with a defined precedence; the same state everywhere, so a dismissed card still leaves the menu and Your Blocks honest; no status colour or badge (Do's and Don'ts) |
| 2026-10-29 | #126 intro sheet: page four of the intro as a `.large` sheet on opaque `systemBackground`, presented once per device the first time the map is quiet (1.5 s, camera at rest) and reopened from the Streets Walked menu's "How Streets Walked Works"; `.catPin` `figure.walk` as the fourth spine symbol, the headline as D5's fourth display surface, a `.headline` permission heading over a `.primary` paragraph by authorization status (or the paused problem's line), Start Recording / Not Now, Open Settings `.borderedProminent` while paused for something Settings fixes, no Start Recording when restricted; Start Recording dismisses first, then runs the menu's path | Two outside voices and the native review agreed on the detent, the copy's honesty about iOS timing, the `.primary` consequence copy and the accessibility contract; Codex alone would have kept the grey symbol and plain bold title; the owner extended the spine and D5 by one named surface each so the sheet reads as the intro, not a system alert |
| 2026-10-30 | #127 Account sheet and account deletion (DS1 to DS8): "Your Account…" in the Account menu opens an inset-grouped sheet with Sign Out, the consequence line and Delete Account, and Privacy Policy; deleting asks once in a dialog, then (Apple users) confirms with Apple in the sheet; a terminal "Your account is gone." line instead of an auto-dismiss; three truthful failure outcomes, including a 202 when the photo sweep lags; Privacy Policy in the menu for everyone | `/plan-design-review` with two outside voices; owner accepted all. App Review 5.1.1(v) and (i); the Apple step must not hide the point of no return, and the copy must never say the account survived when it did not |
| 2026-10-30 | #141 ATM as the sixth data point: `has_atm` boolean, defaulted false, decoded strictly like the other five (D6); ATM last on every surface, captioned "ATM" with `banknote`, VoiceOver "Has an ATM"; the detail points, the Add/Edit toggles and the onboarding rows derive from `BodegaFilter.Amenity`, whose `caption` is the one label source, so the form's "Hot food" becomes "Hot Food" (D5, DS6); the form toggles carry the Filters sheet's VoiceOver labels (DS4); six detail columns while they fit, stacked at xxxLarge on 375 pt (DS1); Must Have may scroll at `.medium` on 667 pt screens (DS2); the boolean and strikethrough stay, unknown vs no is a P2 TODO (DS3, D9); "ATM" means one inside the store (DS7); rollback keeps the column (D7) | `/plan-eng-review` D5 to D9 and `/plan-design-review` DS1 to DS7 with outside voices; owner accepted all. Deriving from one enum keeps four surfaces from drifting; a drop would break installed strict-decoding builds; a tri-state for ATM alone would diverge from the five |
| 2026-11-01 | #147 Share Usage and Diagnostics: the Account menu becomes three sections, [Your Account… / Sign In] / [Show Intro Again] / [Share Usage and Diagnostics, Privacy Policy]; the switch is a native `Toggle` (checkmark item, system VoiceOver value, no custom accessibility value), on by default, per device, unchanged by sign-out or account deletion; flipping it closes the menu with no confirmation, toast or delay, and off means off (no final event) | `/plan-design-review` DS1 to DS7 with two outside voices; owner accepted all. "and", not "&", because the label voice rule rejects an ampersand; the policy link directly under the switch is its explanation, following the Streets Walked menu's own `Toggle` section |
| 2026-11-02 | #150 DS1 to DS11 detail map preview, Directions and Show on Map: preview at a 300 m camera (DS1's ~400 m tuned in QA; not the main map's 0.004° span), grey grouped ground with the pin centred in every state and no spinner, header → preview → row → data points in a 12pt group, Directions prominent first with `arrow.triangle.turn.up.right.diamond`, seven `AppCopy` strings, Locate Me's flight rule with a no-op when already there, the preview kept as a tap alias of Show on Map, a VoiceOver announcement after the landing, the "Maps didn't open." footnote, default control size with 44pt targets deferred to one pass over the detail (TODOS) | `/plan-design-review` with two outside voices; owner accepted all. The 0.004° span showed the neighbourhood with side-street names dropped; the List → detail path was the one place the map was out of sight |
| 2026-11-03 | #154 map look: muted standard tiles on both maps following the system appearance; `POIFilter` (commercial exclusions above block zoom, a wayfinding include list at block zoom and on the preview, DS8 amending D2); the `pin` asset becomes Deli Green (= `AccentColor`), so red is text only; pins glow from `pinGlow` / `catPinGlow` blurred circles behind the circle (7/20, selected 10/28), none under Increase Contrast (DS2, DS3, DS5, DS7); the glyph takes the fill's on-colour (DS1, closing D9); cluster badges green with no glow (DS4); the placement crosshair is the resting pin (DS10); the walked trail becomes cyan breadcrumbs at 8 and 5pt over a 35% track, drawn tracks-then-dots, and a solid line at 3 and 2pt (D1, D3, DS9), with a 500-run cap while breadcrumbs draw (D8); device A/B against main after merge (D4, D7); no wordmark (DS11) | `/plan-eng-review` D1 to D10 and `/plan-design-review` DS1 to DS11 with outside voices; owner accepted all. Four simulator probe rounds (`probe/map-look`): the muted ground makes the pins the subject; red read as stop; indigo vanished at night; the pattern was too busy zoomed out |
| 2026-11-06 | #160 wide layouts: the map's top edge is clear and the List tab keeps the scroll-edge fade (D1): iOS 26, the shipping OS, draws no band over the map, and the 3 to 5% band the iOS 27.2 navigation bar draws, which neither `toolbarBackgroundVisibility` nor `scrollEdgeEffectHidden` reaches, is tracked in #166 with the iOS 27 map-style check; at a measured browse width of 540pt or more (inside the safe areas, eng D1) the Map/List switch leaves the centre for the trailing group as a one-tap toggle naming the other tab, glyph and text, label colour (D2, D3, DS1), between Streets Walked and Account so it keeps its screen position on both tabs (DS2); below 540pt the segmented control and compact menu stay in the centre (#44, #143); no bespoke toolbar motion (DS3); item 3 (onboarding edges) closed as system sheet behaviour (D4); haze measured by a same-band main-vs-branch luminance comparison (eng D2, `scripts/band-luminance.py`); an AX5 landscape UI case (eng D3); dark landscape and Duo captures (DS4); `components.browse-toolbar` tokens (DS5); the List tab's width on wide layouts is a TODO (DS6) | Spec D1 to D4, `/plan-eng-review` D1 to D3 and `/plan-design-review` DS1 to DS6 with outside voices; owner accepted all. The haze was a white band over a map that does not scroll; an icon-only menu took two taps and named the tab you were already on |
| 2026-11-07 | #156 phase two, the tilt: Locate Me and Show on Map land on one block-zoom camera, 420 m, heading kept, pitched 55° with the pitch on the same flight (spec D2, D5); `.realistic` elevation on the browse map, `.flat` on the preview, `.flat` the one-constant fallback (spec D4, AC 12, AC 13); block zoom, the trail bands, the clustering grid and the label candidates read a pitch-blind settled frame (level-equivalent height = distance × the level ratio per map height; the near-field data region), the walked culling keeps MapKit's region (spec D3, eng D2, D3, Shape B, DS2); Show on Map's centre is 74 m screen-down at any heading and its no-op is 30 m / 10% / 5° (eng D5, D6); a cluster tap keeps pitch and heading and never zooms out (`minimumZoomSpan` retired); the pitched `.nearby` radius is MapKit's north edge clamped 200 m to 1 km (DS4); landings level under Reduce Motion, in compact height and while the user's own level holds for the session (DS5, DS6, DS8); the coarse-fix fallback is level (DS9); MapKit's compass and pitch toggle, the toggle only at 840 m or closer and not while placing (DS7); Liquid Glass pins not adopted (spec D1) | Spec D1 to D5, `/plan-eng-review` D1 to D7 and `/plan-design-review` DS1 to DS10 with outside voices; owner accepted all. The probe's tilt frame was the one look decision left from #154; every wide view stays level |
| 2026-11-08 | #166 probe: the band at the top of the map on iOS 27 (about 116 pt tall, roughly 3 to 6% lighter than the map, with a hairline) is MapKit's own top-edge effect drawn inside the map, not the toolbar's scroll edge effect; no public API removes it, so the app does not try to remove it and `{components.browse-toolbar.scrollEdgeEffect}` stays met on iOS 26 only; re-check on each iOS 27.x seed | Simulator probe on iOS 27.2 (#166). Every public toolbar and scroll-edge modifier tried left the hairline unchanged; only hiding private subviews removed it, which is not shippable and comes back after a camera move |
| 2026-11-18 | #170 PR 1 Your Walks (owner D1 to D4, design DS1 to DS8): a sheet under Your Blocks with a Calendar of walked days, one vertical scroll of months opened at the current one, each headed "8 days · 24 new blocks"; days start at 4 a.m. New York time; a dot (the `walked` cyan) only for a day with a walked block, today bold and never green; the grid edge to edge (a new centred exception in Layout) and a list at accessibility sizes; a day opens a level, pan-and-zoom map with the shared trail and "14 blocks  9 new" over "1.4 miles"; estimate and counting lines in `textMuted` footnotes. Cyan widens from the trail alone to the marks of walked history (dots, PR 2 chart line), never a fill | Owner wants to see when, not only where; paging made empty pages and a tap per month, and seven 44pt cells do not fit an SE inside 16pt insets; Deli Green means tappable, so today cannot be green; the counts measure different things, so the footer says which |
| 2026-11-18 | #170 PR 2 Your Walks Progress (design DS6, DS8.5 to DS8.7, eng E6): a Calendar / Progress switch under the title; the chart is a 2pt step line of cumulative walked blocks citywide in the `walked` cyan with no fill, a point for a single day, the y-axis fitted to the range (from zero for All); the header is "312 blocks" in `.title2` over the range's gain or "Since Mar 2024.", swapped to the scrubbed day at a fixed height with no haptic; ranges 1W to All under the chart, read as words; one adjustable VoiceOver element stepping a day at a time, with an Audio Graph. The headline is Your Blocks' count and the line is never shifted to meet it. The per-borough series is in TODOS | "Up 40 this month" was wrong for four of five ranges; a zero-based axis flattens a long-time walker's month; DESIGN.md keeps the one authored haptic for the first add; cyan is a mark, never a wash; topping the line up to the total would date blocks to days they were not walked on |
| 2026-11-19 | #119 no culling under the cap: a walked history at or under the settled band's run cap (500 runs for breadcrumbs, 1,000 for the line) hands MapKit every run once, whatever the view, so a pan settle leaves the drawn set unchanged; over the cap the layer culls to the view + 25% and hides past the cap as before, with the same runs, styles and width bands. Per-tile pieces stay shelved (2026-11-11: retraced polylines drew stray curves on SwiftUI Map) | Device A/B on the iPhone 17 Pro Max (593-run seed, scripted pans at 5.2 km): main had 10 and 12 hitches of 50 ms or more per 30 s, longest 133 ms; no-cull had 0 and 0, longest 16.7 ms. The full rewrite at a band change hitched no more than one frame. At the breadcrumb band the seed is over 500, so both builds cull alike there. Not measured: a history near 1,000 runs at the line bands, or a slower phone |
| 2026-11-19 | #177 PR 1 Share a Walk (eng E1, E4, E6, E7; design DS2 to DS7): a Share a Walk form from Your Walks (most recent walked day) and from a walked day (that day), whose preview is the exported picture itself and whose Share sends exactly that image plus one line of text through the system share sheet; the picture is always dark, in the sender's `walked` cyan as a solid line, with the count in the display register (a fifth surface, for the exported image only) and "My Bodegas" in its band (an exception for the exported image only; #154 DS11's no-wordmark rule for the app's map stands); its type is fixed, a named exception in the Typography scale; `WalkRunsMap` extracted from the day view with Zoom In, Zoom Out and Show Whole Walk for VoiceOver; every promise that walks stay on the phone gains the sharing exception, except the Account sheet's deletion line ("Walked blocks stay on this phone.") and the privacy policy's account-deletion paragraph, which are kept because they describe what deleting an account leaves alone (owner decision). The link, the Shared Walk sheet, the violet and the five-colour rule are PR 2 | Design review DS1 to DS7 and eng review E1 to E9, owner accepted all. A picture alone reads in the thread with no link; a live map preview differed in colour, framing and shape from what was sent; the picture is the one artifact strangers see, so it has one look and carries the app's name |
| 2026-11-19 | #177 PR 2 walk links (eng E2, E3, E5, E7, E8; design DS1, DS5, DS7): a share also carries a link, `https://yukichikawada.github.io/BodegasNYC/walk/#1.<payload>.w`, whose fragment holds the walk (dates, counts, the estimate flag, at most 5,000 block ids) and nothing else; it opens the Shared Walk sheet, which waits for anything presented and comes before the Streets Walked intro, draws the sender's walk in a fifth data colour, `sharedWalk` violet (#7E22CE / #CF8AFF, contrast #5A0FA3 / #DDB0FF), as a solid line at every band, shows the sender's counts with a coverage line when this street file knows fewer blocks, and saves nothing; a phone without the app, or on 1.0.0, gets the static fallback page. The share sheet's items are picture, text, link, all from one frozen walk | Design review DS1 (violet holds against cyan, Deli Green and red under colour-blind simulation; the solid line is the cue that does not rely on colour) and eng review E2, E3, E5, E7, E8, owner accepted all; the night capture of the violet at the four bands was taken before the build continued |
| 2026-11-19 | #180 walk history file (design DS1 to DS6, D1 to D14; eng E1 to E4, A1 to A12): Export History… and Import History… in their own menu section above Clear History; export is a confirmation dialog that says plainly what the file holds, with Export First on Clear History's dialog; import is a sheet on the Account sheet's pattern that previews the file by name, dates and days of recording (never points), always states that the walks mix in and only Clear History takes them out, and ends on "Your walks are in." with Show Your Walks and, when recording is off, Start Recording. Imported days with no ride evidence are estimates, so the Your Walks line becomes "Some days are estimates. Rides may be counted." | Owner decisions O1 to O5 (a file, merge only, one format, two ways in, no encryption), design review DS1 to DS6 and eng review E1 to E4, owner accepted all. A point is a unit the app never shows; dates and days are what a person can check against memory before a permanent merge; a dialog cannot hold a spinner, a retry or a replaced preview; someone restoring onto a new phone is never shown the intro, so the result offers recording |
| 2026-11-24 | #194 Bathroom as the seventh data point: `has_bathroom` boolean, defaulted false, decoded strictly like the other six; Bathroom last on every surface, after ATM, captioned "Bathroom" with `toilet`, VoiceOver "Has a Bathroom"; yes means a bathroom a customer can use, staff-only does not count, and describes the amenity, not whether it works today; the struck-through caption stays the absent cue (no `toilet.slash`); the detail points keep `ViewThatFits`, seven columns while they fit and stacked rows otherwise, with no layout change; onboarding page 2 body lists "bathroom"; rollback keeps the column | Repeats #141 eng D5 to D9 and design DS1 to DS7, so no fresh review pass. The four surfaces already derive from `BodegaFilter.Amenity`; one shape cue keeps the seven points reading alike; a drop would break installed strict-decoding builds |
| 2026-11-27 | #196 data points grid (design DS1 to DS12): a third form between the one row and the stacked rows, a `Grid` of four over three in amenity order, chosen by `ViewThatFits` (row, grid, stacked; accessibility sizes stacked); columns as wide as their widest cell, cells centred, grid on the leading inset at its natural width, no placeholder in the empty slot; 16pt columns, 12pt rows (the DS5 check at xxxLarge found a struck-through first-row caption reads with its own symbol, so 12pt stays), 4pt symbol to caption; row and grid captions one line at their ideal width so nothing squeezes; symbols in a `.caption2`-scaled slot so captions share a baseline; no animation. Measured: grid on 375pt from Large through xxxLarge, on 402pt from xLarge through xxxLarge, row at Large on 402pt and 440pt and below Large on 375pt | Seven points stacked on most phones and text sizes after #194 (about 220pt where the row took about 60pt); the owner took option 2 and every recommended item in `/plan-design-review` (Codex and an independent Claude pass). Equal quarter-width columns were rejected (they stop fitting "Bathroom" at xxxLarge on 375pt) |
| 2026-11-30 | #213 PR 1 the List goes, search moves into Filters (owner 2026-11-30; eng R1, R3, R4; design DS4, DS5): the List tab, the Map/List switch in all three forms, the list slide, List Order, `DistancesTip` and `browse_tab_switched` are removed, and the top bar is Filters (leading), then Locate Me, Streets Walked, Account, Add; the Filters sheet is Search (a field, "Name or address"), Results while the text is not empty, Must Have; results are `BodegaRow`s from a fetch of every bodega, honouring the whole filter, nearest first with a fix and newest first without, with loading (0.5 s), match, search-miss, Must Have miss and failed states; a row clears the text, closes the sheet and flies to the pin through Show on Map's event; the map gains a search-miss card (Clear Search, only when the search matches nothing anywhere) and a load-failed card (Retry, no close) at the empty-state rank | The top bar carried six controls; the list duplicated the map. After Locate Me the map holds only nearby bodegas, so search needs its own fetch (eng R1); without the list nothing else recovered a failed first load (eng R3) |
| 2026-11-30 | #213 PR 2 floating buttons (eng R2, R6; design DS1, DS2, DS7, DS8 and the face table): Locate Me leaves the top bar (now Filters | Streets Walked menu, Account, Add) for a 52pt glass circle at the map's bottom-trailing corner, with a Streets Walked button 12pt above it, 16pt from the trailing safe area, on the card's baseline or 12pt above a card under their column, hidden during placement and the first add, the Streets Walked button also when under 44pt would remain below MapKit's controls; the Streets Walked button is `figure.walk` (or the paused problem's symbol) opening the intro with no history and no recording, else a fixed-width glass capsule with the scope (MN, BK, QN, BX, SI, NYC from a per-cell borough mask on camera settle) over that scope's percentage, opening Your Blocks (the problem's symbol replaces the scope while paused, "—" while counting, `figure.walk` when the count failed); its text caps at `.xxLarge` with the large-content viewer (the second cap exception); the percent format becomes "0%", "<0.1%", one decimal under 10%, whole from 10%, all rounded down; the menu loses Your Blocks and How Streets Walked Works; the intro's find-it-later line names the map corner and the gear; VoiceOver reads the toolbar, the buttons, the bottom card, then the map | The Streets Walked menu held nine items of mixed weight and Your Blocks needed an entry point before the menu dissolves in PR 3 (eng R4 sequencing); most histories read "<1%" under whole percents, so one decimal makes walking visible (owner 2026-11-30) |
| 2026-11-30 | #213 PR 3 Your Walks in one tap, a Settings menu (eng R4, R5; design DS3, DS6, DS7, "Settings menu", "Your Blocks status row"): the top bar is Filters (leading) | Your Walks (`calendar`, one tap to the sheet), Settings (`gearshape`), Add; the Streets Walked and Account menus merge into Settings, sections [Your Account… / Sign In] · "Streets Walked" [Show Blocks] · [Start / Stop Recording, or Recording Paused] · [Export History…, Import History…] · [Clear History…] · [Show Intro Again] · [Share Usage and Diagnostics, Privacy Policy, version]; "Show on Map" the toggle becomes "Show Blocks"; the export pulse moves to the gear; Your Blocks ends on a status section (line plus Stop Recording, Start Recording or Open Settings; it opened the sheet until the owner moved it below the counts the same day) and its footer loses the status lines; focus returns to the calendar or the gear after their sheets close, and to the gear wherever the old menu was the fallback | Owner decisions 2026-11-30 and the design review; `figure.walk` now appears once on the map screen, and recording and the history file commands, used rarely, sit with the account instead of beside the map's two destinations |
| 2026-12-01 | #220 Rewind (spec, eng E1 to E8, design DS1 to DS4): a third floating button, `clock.arrow.circlepath`, above Streets Walked and first to hide for room, inverted label-colour glass while open (the rail's one tint exception); a Rewind card in the bottom slot under placement and over every other card, date over "1,204 blocks · 9 new" at a fixed height over a 58pt day ruler with chevrons; the map draws the blocks walked by the end of the selected day, its new blocks as a solid line over the dotted rest (the one solid line of yours), today included; pins leave while open; no haptic, no play button, the camera never moves; the ruler labels are the third Dynamic Type cap exception | Owner wants to see the walked map grow day by day on the main map; a second tone of cyan fails contrast (#188), so the new blocks differ by shape; a fixed-height card keeps the ruler still while the text changes |
| 2026-12-01 | #221 PR 1 Recap tab (eng D1, D2, E1 to E9, E13, E15; design D1, D3, D5, D7, DS1 to DS5, DS7, DS8): Your Walks gains a third segment, Recap, that plays a month of walking: a month row over every month with a walked day, the picture as the recap frame's map only (one renderer for the tab and the video, no SwiftUI `Map`), labels under it as app text and a Play button and slider over the month's N + 1 steps (the start, then each day); play time min(8, N + 1) s; "· 9 that day"; months with no new block are a still; the recap frame is 360 x 640pt over a fixed 216pt band, framed on the month's walking, its count a sixth display-register surface and "My Bodegas" on it the Shared picture's exception, both for exported media only; the new-block mark is the same cyan at double width | One renderer makes "the video shows what the tab played" true by construction; a fixed band keeps the map's shape and leaves room for Stories controls; a second tone on the trail is not allowed (#188), so the mark is shape |
| 2026-12-01 | #221 PR 3 month-end card (eng E12, E13, E15; design D3, D4, D6, DS6): a `MapBottomCard` content under the streets banner and over "Zoom in to see your blocks.", held back during placement, the first add's whole sequence and Rewind; `play.rectangle` `.secondary`, "October is in." over the month's real numbers, Play Recap and the close; offered for the last finished month with a new block until Play Recap, Close or opening Recap at it, then never again; Play Recap plays the month once its picture is ready (not under VoiceOver, which lands on "Day") | The owner wants the month offered when it ends without a notification; a card that waits until acted on is not lost to a busy open, and a month with no new block has nothing to play |
| 2026-12-01 | #221 PR 2 recap video (eng D3, E5, E10, E11, E15, E16; design DS1, DS3 items 5 and 6, DS5, DS7, DS8): Share Video on the Recap tab makes the whole month's recap frames as an H.264 `.mp4` (1080 x 1920, 30 fps, no audio, Rec. 709) and hands the file, "Walks, October 2026.mp4", to the system share sheet; four privacy lines above it; a determinate making state with Cancel; the failure line above the button; the app gains the add-only Photos key | The video is the recap's exported medium; the probe found the share sheet offers Save Video (and Save Image) only with the add-only key, while the app itself never asks for Photos |
| 2026-12-04 | #249 PR 3b regions (spec PR 3 steps 3 to 5; eng A5, A9; design DS4.5 to DS4.7): distances to bodegas follow the region of the location fix, blocks in New York City only; elsewhere "Around the corner" under the same rule, miles in the same format, and "Under 0.1 miles" for what rounds to zero miles; a share outside New York City carries a version 2 link (`#2.`, the region id first) that draws from its region's street file, while New York City's links stay version 1 byte for byte; a region a build does not know reads as a newer format and a version 2 link that does not decode as damaged; the Streets Walked button's hint is "Shows your block counts." in every region and its large-content title the full place and state; Clear History asks "Delete walks in every region?" once two regions have walked blocks | Design review DS4.5 to DS4.7 and eng review A5 and A9, owner accepted all. New Yorkers measure in blocks, nobody else does; a link that names no region would read Lancaster ids against New York's streets |
| 2026-12-05 | #251 PR C Los Angeles screens (design DS1, DS2, DS3.1 to DS3.9; eng E1, A11, A12, A14): a region carries a palette and a voice; Los Angeles County walks in the `walkedPacific` blue (#1D4ED8 / #6EA8FF; Increase Contrast #1E3A8A / #A9CBFF) and drives in the `driven` gold (#9A6700 / #FFD60A; #7A5200 / #FFE98A), a block walked and driven as stripes, driven under walked; the feature is "Your Streets" and the calendar "Walks and Drives" there, freeways "the 405"; Your Blocks lists a Los Angeles County total and a Lancaster row, each blocks walked or driven counted once with "212 walked · 1,904 driven" under it, a Freeways section by route ("31 of 96 miles", by driven tenths, driven routes first, "Each direction counts."), the Motion row's "Drives aren't counted without Motion & Fitness." and, off every street inside the rectangle, "Blocks aren't counted here yet. Your history is still saved."; the map button says AV while the map's centre is on Lancaster's streets, else LA; a driven calendar day gets a gold dash and opens; Rewind says "Walks only for now.", Progress and the bars "Blocks walked", and Rewind hides the driven layer; a shared walk, and each recap month (its place line, VoiceOver value, picture and video), names the area walked: "Lancaster" for a walk only there, else "Los Angeles County" | Owner's choice on the third colour board (Pacific blue and gold) and the design review's decisions; New York City changes by no pixel and no character |
| 2026-12-06 | #251 PR D texts driving makes untrue (design DS2, DS3.8; spec PR D): in Los Angeles County the recorder card says "Your Streets needs location set to Always.", Import "Your Streets isn't available right now." and walks and drives from its menu hint to its last line, the calendar's footer "Miles count walking and driving on streets and freeways", its estimates "Rides may count as walks.", the failure lines "Your history is still saved.", the loading line "Finding walks and drives…", the day map "Map of this day.", and the calendar and Export hints walks and drives; the outside-every-region line, "This isn't a walk history file." and the walks-only surfaces keep their words; the purpose strings become one text true for both regions (Always "Fills in the streets you walk, and in some places drive, ...", full accuracy "Blocks only count with full accuracy location.", Motion "Tells walks, drives and bike rides apart, ..."); from 1.4.0 the privacy policy describes drives, freeways, Your Streets, the 15 m / 45 m spacing and Motion's three answers (held on `release-1-4-0-privacy-policy`, merged on release day; until then only two corrections true for 1.3.0 land: the export exception and Clear History under Settings); the stripes keep MapKit's drawn dashes, about four to five times the line's width, not the review's twice | Design review DS2 and DS3.8: change only what driving makes untrue, New York by no character; a purpose string is one per app, so it is written for both. Owner, 2026-12-06: the Los Angeles copy table and the three purpose strings taken as written, the stripes kept as built, the policy held for the 1.4.0 release |
| 2026-12-06 | #252 PR B the Bay Area as region 3 (design DS1 to DS3, DS1.1 to DS1.4, DS2.1, DS2.2, DS3.1; eng E3): the Bay Area's palette is Iron and Gold, after San Francisco City FC: walks in a new `walkedIron` asset (#1F2933 / #E3E7EC; Increase Contrast #000000 / #FFFFFF, no track), drives in the existing `driven` gold, a block walked and driven as stripes (the gold line with iron over it in dashes), a Bay Area walk drawn in #E3E7EC on the always-dark pictures; the region is "The Bay" (its total row, the share form's place, Clear History's list), the map button BAY, SF or CV; Your Blocks lists the total and two city rows, San Francisco then Castro Valley; freeways are bare numbers ("280", "101", "880"); the empty state "Walk or drive somewhere. Hella blocks to go."; the freeways footer stays "Each direction counts." (DS2.1); every other string is Los Angeles's | The owner asked for the club as the inspiration and picked Iron and Gold from a board of club palettes; gold means driven in every region, so only the walked colour is the Bay Area's own. Iron sits near the map's ink, so the walked mark's form carries it on the map and the real-tile captures beside street names go to the owner |
| 2026-12-06 | #252 PR B palette amended (owner, after real-tile captures on a board): the Bay Area's walked asset becomes `walkedBay`, Los Angeles's Pacific blue in light (#1D4ED8, Increase Contrast #1E3A8A) and pale iron at night (#E3E7EC, Increase Contrast #FFFFFF); driven stays the `driven` gold, the stripes keep their form, the always-dark pictures keep #E3E7EC | The owner saw iron on real light tiles, where the solid walked line at far zoom read like a map road with the street's lettering on it, and chose the Pacific blue for light mode; pale iron tested well on real dark tiles and stays |
| 2026-12-21 | #280 PR 2 the Milestones record (design DS1, DS4, DS7 to DS9, DS11 to DS13; owner D5, D6): Your Blocks gains a Milestones section after the counts, three latest earned and three nearest next, and See All pushes a list by region; a place's tiers are 9pt dots in its region's walked colour, filled when earned and rings when not, always beside the number now; a freeway's percent says "of main lanes" | The owner chose breadcrumb tiers, and a summary with its own list so the record never buries the block counts the sheet exists for; amends Your Blocks' "no progress bars, no cyan" for these dots only |
| 2026-12-21 | #280 PR 3 the milestone moment (design DS2, DS3, DS6 to DS9, DS11 to DS13; owner D1): a bottom card under the recorder's for milestones not yet seen; a big one opens a full-screen celebration, lights on for a share of a place, then a spinning medal with coins, rays and a haptic, once and only from a tap; a picture to share with the medal and no map; the record's list reopens it at rest | The owner asked for a loud celebration; it is the one exception to no confetti or badges, the second authored moment and the second haptic, and stays behind a tap so it never interrupts a walk or a drive |
| 2026-12-22 | #306 Import History: the preview rises to `.large` and saving returns to `.medium`; while the blocks are counted the sheet already says "Your walks are in." over "Counting your blocks…", and its button is Close, becoming Done when the count ends | The owner's own import: at half height the warning that an import can't be taken out sat under Add, and Done beside a spinner read as finished when it wasn't. Close stays because the walks are saved and the count goes on without the sheet |
| 2026-12-23 | #299 Locate Me hides last: when it cannot sit 12pt above a bottom card and still clear the top bar and MapKit's controls, it goes too, element included, and comes back when the card goes or shrinks; the card gives up no height and the rail does not move beside it in portrait | At the largest text size the button sat under Add on an iPhone SE and over MapKit's 3D toggle on a 17 Pro at block zoom; a hidden button beats one that covers another. Most cards have no close, so a tall one keeps the rail hidden while it is up: "Couldn't reach the map." on an SE at the largest text size, until Retry succeeds |
| 2026-12-23 | #307 the milestone medal on the map (owner direction C; design D1 to D5, DS5 to DS14): the milestone card is gone; its medal, or a fan of up to three, drops bottom leading with a short label and a chevron, dips once, opens on a tap and leaves on a flick down, with a light haptic, the app's third; "Couldn't reach the map." now outranks it | The owner found the card too muted for an achievement and its x like a web pop-up; amends "no medal anywhere else" for this one place. The x on the other cards is a separate issue |
| 2026-12-23 | #313 bottom cards are flicked away (spec D1 to D9, eng E1 to E7, design DS1 to DS11; DS11, decided on the build: a card that is flicked away shows whole, and scrolls with its x when it would not): the recorder card, the add tip, the streets banner and the recap card lose their x and leave with the medal's flick down, under a small `.secondary` grabber; one dip per launch shows the way; a card that has to scroll keeps its x, as do Rewind, the tip popover and the form's tip; a flicked recap is retired for good, as its x did | The owner found the x like a web pop-up (2026-12-22), and the slot now has one way to send a message away. A 40pt drag can retire a recap by mistake: kept to match #221, since the month stays in Your Walks. Voice Control cannot be checked on a simulator, so it is an owner device check |
| 2026-12-25 | #280 PR 4 milestone notifications (design DS7, DS10, DS13; owner D3): a local notification for milestones earned while recording in the background, in the medal's words, passive while driving; one permission row, "Get these when they happen." with Notify Me, on the first new milestone's resting screen; Milestone Notifications in the Settings menu only after a no, or once the row was passed over, when it raises the prompt; a tap opens the milestone and its celebration still plays | The owner wants to hear about a milestone with the phone in a pocket. A prompt out of nowhere is refused, and once refused only Settings can undo it, so the ask comes when its worth has just been seen; a banner or sound at the wheel is a distraction |
| 2026-12-26 | #297 PR 1 neighborhood milestones (design DS5, DS7 to DS11, DS13; owner O1 to O4, E5): a quarter, half, three quarters and finished (95%) of each of New York City's 197 neighborhoods; half and finished celebrate, the others are quiet; "Walked half of {name}." everywhere; rows in Your Blocks only; the finished medal is a checkmark over FINISHED; the shared picture is the outline | A borough's percent moves too slowly to reward a week of walking. A picture that leaves the phone shows a published boundary and never where someone walked |
| 2026-12-26 | #297 PR 2 the Neighborhoods screen (design DS1 to DS6, DS9 to DS15): a badge that is the neighborhood's shape with its walked streets in it, on a solid circle once finished (white in light mode, the ground's colour in dark); one panel per borough with its map; a neighborhood's own screen with its four tiers; amends "no badges" and the Your Blocks sheet's "no cyan" for these two screens | The owner chose the shape and the layout from a board. A grid of started neighborhoods shows how far a walk has filled each one, which a percent does not; 197 rows in the Milestones list would bury the rest |
| 2026-12-30 | #323 the trophy case (owner O1 to O5; design DS1 to DS14, board picks 1A 2A 3C 4A 5A 6A 7A): See All opens a screen of badges in place of the Milestones list; a place is its own shape with its streets in it, a freeway a marker that fills, a distance a struck medal, a first a ring and a glyph; panels per region with a subhead per family; solid once earned, cut out in the ground's colour in dark mode; amends "no badges" and the Your Blocks sheet's "no cyan" for this screen | The owner chose each look by eye from three. The list said what was reached and showed none of it; the badge shows which streets. Both outside design voices asked for labels inside a region's group of up to 30 badges |
| 2026-12-30 | #323 PR 2 a milestone's own screen (design DS11, DS12): a cell of the trophy case and a small medal on the map open a place's, a distance's or a freeway's own screen, as a neighborhood's has; a big milestone not celebrated yet opens its medal first and Done lands there | A cell has room for one number; the tiers, their dates and what is left had been for VoiceOver alone since the list went. Opening the detail first would bury a celebration nobody has seen |
