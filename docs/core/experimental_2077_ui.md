# The 2077 interface

The third interface style under **Experimental Mode** (`AppUiStyle.city2077`, stored as `2077`). How the mode is stored, what wins over it and what a room behind the pages is, is told in [experimental_1999_ui.md](experimental_1999_ui.md); both styles share those parts. This page has only what is different.

## The idea: the same room, 78 years later

It is the study room of the 1999 interface with the same camera and the same five things. The plaster has become concrete, the plinth a projector, the things on it lines of light, and a city has grown over the town outside. The tower still tells the time of the device, and the sun over the city is still the one over the reader.

Three rules keep it quiet enough to study in:

1. **Cyan is what the machine shows**: data, a choice, the place where the reader is.
2. **Yellow is the one thing to do next.** There is one yellow button on a page.
3. **Red is danger** and nothing else.

Everything on the screen is real. There is no made-up telemetry, no code that runs down a wall and no text that flickers. The signs in the city carry arrows, books and stars, no names.

## Looks

| Part | Where |
|---|---|
| Colours by night and by day | `N77Style` |
| Theme of all Material parts | `N77Theme`, reached through `AppTheme.city2077Theme` |
| Cut corners at 45°, and the shapes made with them | `n77_shapes.dart`: `N77Cuts`, `N77CutBorder`, `N77FrameBorder`, `N77InputBorder` |
| Headings, figures, rows, counts, clock frame, tally | `n77_parts.dart` |
| Navigation | `n77_nav.dart` |
| The sheet beside the room, its margins and the title on it | `n77_sheet.dart`: `N77SheetEdge`, `N77Margin`, `N77Head` |
| Cover of the dashboard | `CityCover`, with `N77Pointers` and `N77Week` |

- Corners are cut by 8, 12 or 16 px and never rounded. A panel loses the corner where its text ends; a button loses two, across from each other, as the letters do.
- The display face **N77Cut** is our own. `tool/n77_type` draws it from strokes with cut corners and writes the font files. It says what a thing is: titles, figures, the words on a button. Whatever has to be read is in the face of the device. Its figures are all of one width. It has the letters of the Latin languages, German ones among them; Chinese headings are in the face of the device, in a heavy weight.
- Night and day change places at once (`N77Style.lerp`). Halfway between the two, text would fall below its contrast. `test/core/theme/n77_theme_test.dart` holds text to 4.5:1 (body text to 7:1) and edges and focus to 3:1 on every ground.

- **One left edge.** The arrow of a page, its title and everything below it begin at the same margin (`N77Margin`). The main key of a page is as wide as a phone and begins there too: use `N77Key.or(context, button)`, which gives other interfaces the full width.
- **The title of a page on the sheet is large**, with one real fact hanging below it (`N77Head`: how many are due, how far a session has got). The title stands at the same height with and without a fact, so every page uses `N77Head` and not a `Text`. Do not say the same thing again below it. On the cover, and where the text of the device is large, it is a common title.
- Something that counts up under an app bar goes in `N77Bar.or`, so that it ends at the margins.

Widgets ask `N77Style.maybeOf(context)` and `R99Style.maybeOf(context)`; `hasRoomBehind(context)` is true for both. What is the same in both keeps its `R99` name (`R99Conductor`, `R99PageTurn`, `R99Gaze`, `R99Minutes`, `R99Surroundings`).

## The room is painted live

`N77Scene` paints the room and the city with one shader (`shaders/n77_scene.frag`) from eight plates. They hold no colours but light, traced once by the tools in `tool/r99_plates` (`bin/neon_room.dart`, `bin/neon_city.dart`):

| Plate | What its channels are |
|---|---|
| `room_light.jpg`, `room_more.jpg`, `room_even.jpg` | how much of the light of the window, the projector, the lamps, the sun and the walls every spot of the room gets |
| `city_light.jpg`, `city_lamps.jpg`, `city_more.jpg`, `city_glow.jpg` | the same for the towers, with their windows and signs, in four rows one behind the other |
| `city_tower.jpg` | the tower with the time again, large enough for the way in |

The room goes on to the right of its picture by a third (`N77Scene.all`): beside a sheet the camera has turned, and below a short one that part is seen.

So the hour can change without another picture. `N77Hour` says what light there is: the interface decides whether it is night or day in here, and the sun over the reader decides how late. By night the sky never gets brighter than dusk, and by day never darker than the haze of an early morning.

By day the sun of the reader goes over the floor and the sill: `N77Hour.from` says where it comes from, and the shader cuts its light at the window. By night something flies by now and then and throws its light the same way (`N77Scene.passing`). The thing on the projector is a lamp too.

The four rows of towers are followed from the eye one by one, as the depths of the 1999 window are. They pass behind each other when the phone is turned, and they can grow. Cars, flyers and the clock on the tower are drawn in the shader. With `gone` the viewer walks through the room to the window.

## The things are solids, and lines of light on their way

At rest a thing is a solid with lit edges. `N77Body` reads `assets/n77/objects.body`: the faces and edges of the five things of 1999, in one order from back to front that holds from wherever the eye may be, each of cloth, paper, slate or brass, or lit from inside. What is painted on them in 1999, as doors, windows and labels, comes as shapes of its own (`Prop.marks`), because worn paint makes ragged edges.

While one thing becomes another it is lines. `N77Hologram` reads `assets/n77/objects.scan`: the solids of the five things of 1999, scanned into the same number of short lines each (60 levels of 172). The lines are in the same order in every thing, from the foot up and around the middle, so a change of tab is every line going to its place in the next thing. The change goes up through the thing, each line lands a little beyond its place and comes back. A change that is given up goes on from where it is (`N77Hologram.keep`).

By night the lines are light and are added to the room. By day light would not be seen, so they are ink.

## Pages beside the room

On a wide window a page lies on a sheet beside the room, on a phone below it. `N77Extent` measures how far the page in front goes down. If that is less than three quarters of the window the sheet ends there, with a cut corner, and the room goes on below it. It gets longer at once, before there are words on the new part, and shorter only after they are gone. A page that has something at its foot, or a sign in its middle, keeps a whole sheet. The first page of the mentor uses this: the field to answer in stands below the first words, and goes to the foot when the talk begins.

## Motion

Off at once and there at once: a relay, not a feather. The curve is `N77Motion.curve`, 140 ms for a small thing and 240 ms for a panel. Nothing is faded where something can move.

- **Pages** are wiped by an edge of light at 45° (`N77Wipe`), which takes the old page off and puts the next one on. On both sides of it the sheet is bare for a moment, so that two titles are never read as one, and the light does not leave the sheet. Pushed pages use the same edge.
- **What two tabs share goes along** (`N77Carry`): the yellow key, and the figures that are on both pages. Mark them with `N77Token` and the same tag. A plate travels with its largest words, and its ends follow a sheet that comes from the side. On a phone, where the sheet comes from below, they wait for it.
- **The navigation light** goes to the next key with its front edge first and its back edge after it.
- **The camera and the sheet** hang on springs that do not swing over.
- **The way into the interface** is `N77Arrival`, 4.9 s, and a tap skips it. An edge goes over the old interface and leaves an empty room; the viewer goes to the window; on the tower the year runs to 2077 while the city grows in the dust of the work and it becomes evening; when the year stands, the lamps come on and the dust settles; the board shows the time again, the viewer goes back, the thing rises from the projector, and the edge brings the pages. The interface changes at 660 ms, while the picture stands still. A frame that takes long makes the film late instead of cutting it. Coming from 1999 the year starts there, and going back to 1999 it runs back from 2077 (`R99Stage.enter`).
- It becomes evening once, and morning once for who wants it light. Nothing flashes.
- With reduced motion nothing moves: the change is immediate, the city stands still and the thing does not turn.

If a plate or the shader cannot be loaded, the pages stand on a plain ground and everything still works.

## Rendering load and baseline hardware (estimated)

The figures below are derived from the shaders (`shaders/n77_scene.frag`, `shaders/r99_lamp.frag`, `shaders/r99_outside.frag`) and decoded RGBA8 texture sizes. They have not yet been benchmarked on physical devices; treat them as a baseline reference until on-device frame timings are measured.

### Decoded texture footprint (RGBA8)

- **2077** (`n77_scene.frag`, 8 samplers resident at once): ~**104.2 MB** (`room_light`/`room_more`/`room_even` at 2560×1415 = 41.5 MB; `city_light`/`city_lamps`/`city_more` at 1560×3120 = 55.7 MB; `city_tower` at 640×2784 = 6.8 MB; `city_glow` at 390×195 = 0.3 MB), plus ~1.3 MB for `objects.body` / `objects.scan`.
- **1999** (`r99_outside.frag`, `r99_lamp.frag`, per active tab): ~**30 MB** (`town.png` + `town_glow.png` ~13.5 MB; active plate 1920×1080 ~7.9 MB; active `lamp/*.jpg` 1280×1830 ~8.9 MB).

### Main shader cost

All three fragment shaders run in `precision highp float` (FP32) at native physical pixels with no DPR cap. The 2077 room dominates the frame budget:

- **2077 wet-floor reflection (`mirror()`):** a 4×4 nested loop sampling 2 city textures per tap (**32+ texture fetches per pixel** on top of room/city shading).
- **2077 city window:** 4 depth layers × 3 textures plus procedural `cars()`, `flyers()`, and `clock()`.
- **1999:** roughly 1/3–1/4 of 2077's cost (`r99_outside.frag` covers only the window; `r99_lamp.frag` runs only at night and exits early on unlit wall pixels).

### Mobile baseline for steady 60 fps

Using **Apple A-series** chips as the primary reference baseline (for sustained **60 fps** without noticeable drops while the scene animates or tilts), with rough **Snapdragon** and **Dimensity** GPU-tier equivalents in parentheses:

| Mode | Tier | **1080p @ 60 fps** (`~156M px/s`) | **2K @ 60 fps** (`~276M px/s`) |
|---|---|---|---|
| **1999** | Minimum | **A11** (≈ Snapdragon 730G / 750G · Dimensity 800 / 810), 4 GB RAM | **A12** (≈ Snapdragon 778G / 855 · Dimensity 1100 / 1200), 4 GB RAM |
| **1999** | Recommended | **A12** (≈ Snapdragon 778G / 855 · Dimensity 1100 / 1200), 4 GB RAM | **A13** (≈ Snapdragon 865 / 870 · Dimensity 1200 / 8000), 4–6 GB RAM |
| **2077** | Minimum | **A13** (≈ Snapdragon 865 / 870 · Dimensity 1200 / 8000), 4–6 GB RAM | **A15** (≈ Snapdragon 8+ Gen 1 / 8 Gen 2 · Dimensity 9000 / 9200), 6 GB+ RAM |
| **2077** | Recommended | **A14** (≈ Snapdragon 888 / 7+ Gen 2 · Dimensity 8100 / 8200), 6 GB+ RAM | **A16** (≈ Snapdragon 8 Gen 2 / 8 Gen 3 · Dimensity 9200+ / 9300), 6–8 GB+ RAM |

*Notes:* Chip mappings compare rough sustained GPU shader/bandwidth class only, not CPU or single-core scores. Older entry-level chips (e.g., Snapdragon 4xx, Helio G-series, <4 GB RAM) will likely drop frames in 2077. High-refresh **120 fps** modes double the pixel throughput requirement.

### Desktop / PC baseline for steady 60 fps (Native & Web)

| Tier | **1080p @ 60 fps** (`~124M px/s`) | **2K @ 60 fps** (`~221M px/s`) | **4K @ 60 fps** (`~498M px/s`) |
|---|---|---|---|
| **Minimum (2077)** | Intel **UHD 620 / 630** or AMD **Vega 8** (1080p windowed; expect ~30–60 fps fullscreen), 8 GB RAM | Intel **Iris Xe** or AMD **Radeon 660M / 680M**, 8–16 GB RAM | **Apple M1 Pro** or discrete **GTX 1650 / RTX 3050**, 16 GB RAM |
| **Recommended (2077)** | **Apple M1** · Intel **Iris Xe / Arc** · AMD **Radeon 680M / 780M** · **GTX 1050 Ti / 1650+**, 8–16 GB RAM | **Apple M1 / M2** · **GTX 1650 / RTX 2060+**, 16 GB RAM | **Apple M1 Pro / M2 Pro+** · **RTX 2060 / 3060+**, 16 GB RAM |

- **1999 on desktop** runs smoothly at 60 fps on essentially any modern integrated GPU (Intel UHD 620 / Vega 8 / Apple M1 and newer) at 1080p–2K.
- **Web overhead:** CanvasKit + WebGL/ANGLE typically adds ~**25–40%** GPU/CPU overhead compared with a native build. On 4K monitors, shrinking the browser window to ~1280–1920 px wide or enabling reduced motion cuts the sustained load by 3–4×.

## Making the assets again

```sh
cd tool/r99_plates
dart run bin/scan.dart ../../assets/n77/objects.scan
dart run bin/body.dart ../../assets/n77/objects.body [preview.png]
dart run bin/neon_room.dart <samples> ../../assets/n77/room_light.jpg ../../assets/n77/room_more.jpg ../../assets/n77/room_even.jpg
dart run bin/neon_city.dart <samples> ../../assets/n77/city_light.jpg ../../assets/n77/city_lamps.jpg ../../assets/n77/city_more.jpg ../../assets/n77/city_glow.jpg ../../assets/n77/city_tower.jpg
cd ../n77_type
dart run bin/make.dart ../../assets/fonts
```

The plates in the app were made with 100 samples for the room (17 minutes on 20 cores) and 48 for the city (2 minutes); 4 are enough to look at. The head of each file says what its arguments are and what every channel of its pictures holds.

## Tests

- `test/core/theme/n77_theme_test.dart`, `n77_shapes_test.dart`: contrast, cuts.
- `test/core/widgets/n77/`: one file for each part, among them the light at every height of the sun, the changes of the hologram and the order in which the way in happens.
- `test/features/n77_screens_test.dart`: every screen of the golden registry on a phone and on a desktop, by night and by day. Nothing may overflow and everything that can be tapped is large enough. Set `STUDYKING_SCREENSHOT_OUTPUT` to a folder to get the pictures.

## Credits

Art direction and collaborative frontend work on this interface: **[@Zyyandrop](https://github.com/Zyyandrop)**.
