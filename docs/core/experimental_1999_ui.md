# Experimental mode and the 1999 interface

Settings > Interface Style has an **Experimental Mode** switch. While it is on, the user can pick an interface style: **Standard**, **2077** ([experimental_2077_ui.md](experimental_2077_ui.md)), or **1999**, one lamp-lit study room at the end of the century, seen by night or by day. Only the presentation changes. No study data, routes, names or behaviour depend on the style.

## Settings

| Field | Type | Meaning |
|---|---|---|
| `SettingsBox.experimentalModeEnabled` | `bool` | Shows the style choices and lets them take effect |
| `SettingsBox.uiStyle` | `String` | `AppUiStyle.storageKey`: `standard`, `1999` or `2077` |

Read `SettingsBox.effectiveUiStyle`, not `uiStyle`: it returns `standard` while experimental mode is off. The picked style is kept, so turning the mode back on restores it. Unknown stored values fall back to `standard`. Both fields are part of the backup format.

High contrast always wins. While it is on, the app uses the high contrast themes and the settings section says why the 1999 style is not showing.

## The idea: one room, five objects

First there is a thing, then there is an interface. Behind the main tabs lies one room with a plinth and a window (`R99Room`). Every tab puts a different object on the plinth, and that object is the only thing that is lit:

| Tab | On the plinth | Page |
|---|---|---|
| Home | books stacked into a house | *cover*: the room is the page |
| Subjects | a card catalogue whose drawers are stairs | *sheet* |
| Practice | a pencil that is a lighthouse | *sheet* |
| Mentor | a desk lamp bent over a book | *sheet* |
| Focus | an hourglass | *sheet* |

On a *sheet* the camera turns until the plinth stands in a strip beside the navigation, and the page is read on plain ground at its side. Below 1240 px it stands in a band above the page instead (`R99Room.bandIn`), as long as the window is at least 640 px high and nobody is typing. A page opened on Home is read as well, so the camera turns to the house as long as it is there (`R99Cover`). Other pushed pages stand on a bare wall (`R99Ground`). They turn in like a leaf, and the book of a subject flies from the shelf to its page (`R99Spine.tag`; `TabNavigator` only lets things fly in this interface). When Home is scrolled, the room goes dark behind the text (`R99Cover.sunk`), and when a sheet opens in one tab the whole window does (`R99Dusk`).

### One object becomes the next

A change of tab is one movement, and nothing in it is a fade between two things. Every part of the object becomes a part of the next one, one after the other: each book of the house grows into one drawer of the catalogue, from the ground up, the walls close around them, and the roof lies down as the lid. The camera moves at the same time, the sheet follows behind the object, and the page turns in like a leaf. The light is never out: whatever shines in one object is carried to the place where the next one shines.

The frames in between are pictures too. `bin/morph.dart` in `tool/r99_plates` traces them, 73 to a film, for each two objects by night and by day (`assets/r99/morph/*.r99`). The way back is the same film run backwards.

Everything starts on one beat. `R99Conductor` waits up to 150 ms for the film and the plate, and then lets the camera, the object, the old page and the caption go together. The first beat of all, when the app opens, waits up to 900 ms for the room.

| What | When, from the beat |
|---|---|
| Old page out (`R99PageTurn`) | 0 to 140 ms |
| Mark in the navigation | 0 to 520 ms, on a spring: 90 % of the way after 130 ms, then a little too far |
| Camera (`R99Room`) | 0 to 800 ms, on a spring that does not swing over |
| Sheet | with the camera, never over the object |
| New page in | 380 to 840 ms; back to Home 480 to 940 ms |
| Object (`R99Morph`) | 0 to 706 ms, half of it done after 250 ms; then it lands |
| Landing (`R99Give`, `R99Landing`) | 706 to about 1050 ms; in the first 160 ms the last frame gives way to the plate |
| Caption over the strip | 720 to 1070 ms |

- A spring pulls the change along (`R99Morph.spring`: 1.35 s, bounce 0.3). It is off with a tug, slower the nearer it comes, and stops where it hits, still at a quarter of its highest speed. Something that eases out to nothing never arrives, and then there is nothing to feel.
- The spring counts how much has changed, not frames: in the first and the last frames of a film little happens, so they go by faster (`R99Reel.placeOf`).
- A picture on the screen is the mean of all frames that went by since the one before (`R99Strip.sharesOf`), as an open shutter would see them. So no frame is held and none is skipped, at any pace and on any screen. Showing the nearest frame instead is what a judder is. The light in the room follows the frames, not the clock.
- The camera moves a finished picture. Nothing in the room is laid out or painted again for it, and the rain is cut where the glass ends (`RainPane`), so the canvas needs no arched clip in every frame.
- The frames are smaller than the plates and lose their grain. `R99Grain` puts it back while a film runs, or things would look out of focus as soon as they move.
- `R99Films` opens the four films that can come next while nothing moves. `R99Strip` decodes a few frames ahead and drops the ones that were shown.
- Going back during a change turns the spring round. It keeps the speed it has, so the object brakes first, and then the film runs backwards. A third tab lets a shorter spring finish the change first, without a landing. The camera keeps its speed too. Tapping is never blocked.
- If the film cannot be read, the plates cross-fade.

### What a tap feels like

The object answers the finger, not the tap, and the change has an end that is seen.

1. **Finger down.** The object gives way in the next frame, by about 1 to 2 % of its height. `R99Touch` around the navigation tells `R99Conductor`, and `R99Morph` listens. It stays down while the next page is built, so a long frame there does not show. If the finger only touches the tab that is open, it comes back up.
2. **Let go.** It rises a little and changes.
3. **Landing.** Just before the end it drops, and the plinth takes the blow: it is pressed together by 1 to 3 %, swings back once and is quiet after a third of a second. The shadow under it gets tighter, a few grains of dust leave (behind the open drawer they are hidden), and at night the lamp burns a little brighter for a moment. A phone gives a light tap (`HapticFeedback.lightImpact`), and a fainter one when the change begins.

How an object gives way depends on what it is (`R99Build`): the books are pressed together, the chest and the lighthouse a little less, the lamp nods and the hourglass rocks. What hangs on a joint comes later than the rest and swings longer. Keep it that small. These are things of wood, paper and brass, and twice as much makes rubber of them.

`R99Give` adds up the answers of springs to every push (`R99Swing`), so a new tap in the middle of a landing never makes anything jump. The pictures are bent on a net (`R99Mesh`) that ends before the window and the front of the plinth. While sand is drawn over the hourglass, that one stays firm.

### The room has depth

Turn the phone and the room turns with it, as if one looked into a box. On a computer the eye follows the mouse (`R99Eyes`, `R99Gaze`). There is no setting for it, and nothing is stored: only the turns since the last moment are read.

- **Where the eye is.** `R99Tilt` reads the gyroscope of a phone, and gravity where there is none; in a browser `r99_tilt_web.dart` reads `devicemotion` instead (Safari asks for permission at the first tap). When a phone turns to the left, the eye goes to the right. It stops softly at 24 degrees, and a phone that is held differently becomes the new straight ahead after a few seconds, so nobody has to hold it in a certain way.
- **The room.** `R99Depth` knows how far away everything is. The wall and the window stay, the object goes against the eye by up to 16 px of the plate, the front of the floor by more, all as geometry says for an eye that is 7.5 m away and moves by 42 cm. The plate is bent on a net for that. The whole picture sways by up to 1.2 % too, and is drawn 2.6 % too large, so its edge never shows.
- **Outside the window** is no picture any more but a sky and five depths before it: the roof across the yard at 4 m, the street, the clock tower at 19 m, the quarter behind it and the hills at 120 m (`R99Outside`, `shaders/r99_outside.frag`). For every point of the glass the ray from the eye is followed to each of them, so the tower goes behind the bars and other roofs come out from behind the frame. With the eye in the middle it shows what the plate shows, and a test holds it to that. They are traced once by `bin/town.dart` and take the light of the hour in the app (`R99Hour`), which is why the sky can change with the tab and with day and night.
- **The light of the night.** The lamp and the moon hang in the world, not in the phone. When the phone turns, the pool on the wall goes to the other side, the shadow of the object leans the other way, the light creeps round the object, and the moon on the floor turns (`R99Relight`, `shaders/r99_lamp.frag`). None of that is painted: the renderer has measured for every spot which share of its light is the lamp's, with the lamp in five places (`bin/lamp.dart`), and the shader takes that light away and puts it back where it belongs. What goes is divided out and what comes is added, so neither the edge of the old shadow nor the grain in it is seen. While nothing moves the shader does not run: `R99Print` keeps what it drew, because the rain has the room drawn anew for every frame, and without a graphics card those sums took as long as all the rest. The lamp is back in its place before one object becomes another, because the films know only that one.

### Outside it is as late as it is

The clock on the tower, the light over the town and the week on Home go by the clock of the device, minute by minute (`R99Minutes`), and are right at once when it wakes up.

- **The sun.** `Sun.over` works out how high it stands over the reader, right to about a minute of time. `R99Hour.under` gives the town the light for that: deep night with stars, dawn, a clear hour, a warm evening. Dark mode stays dark and light mode stays bright whatever the sun does, so by night the sky never gets brighter than dusk, and by day never darker than mist; by day the lamps of the town burn only while the sun is down.
- **The place** is the town that the time zone of the device is named after (`ReaderPlaceService`, `placeOfTimeZone`). That takes no permission and no network, and nothing about it is stored or sent. In a zone as wide as China the sun of that town can be up to three hours ahead of the one overhead, far in the west. Without a place the window keeps the light of its plate.
- **No weather.** The rain rises, whatever falls outside: that is what this room is about.
- **The week** (`R99WeekRuler`). The mark stands at the line of today's date at midnight and has come to the line of tomorrow when the day is over. So midnight is one more small step and no jump. The covers of both interfaces also say in words which days are lit (`studyWeek`), for screen readers. At large text the names of the days turn into initials.

### The way in

`R99Rewind` plays when the style is switched on: 5.6 s, and a tap skips it. The page sinks behind a wet pane. The clock of the tower stands there, the rain stops, one minute ticks back, and then hands and years run back while the rain rises. The year 2000 hangs for a moment, 1999 falls into its notch, and the camera draws back through the window until the room stands exactly where the interface has it.

- **One clock.** What is seen up close (`R99Tower`) is drawn, what is seen from the room comes from the shader. Both take their place, size and light from the same numbers (`R99Anchor`, `R99Hour`), and a test holds those to the shader. When the clock was copied to two places, its hands once turned in the wall of the tower.
- **The camera is heavy.** Its way is measured in equal parts of the size, not in pixels, and it needs half a second to get going and a whole one to stop (`_Pull`).
- **Near things go faster.** The house on the plinth comes into the picture after the wall behind it. For that the plate is taken apart: `R99Behind` has the wall without the object but with its shadow, and the shape of the object. Bending one picture instead pulled the window sill into a smear.
- **Light changes once.** The sky brightens evenly while the camera goes back, the pale ground under the words waits until the object has arrived, and the last frame of the film is the first one of the room to within one step out of 255.

To judge a change, look at single frames and at the difference from each frame to the next. A flash or a jerk that nobody can name is a spike there.

With reduced motion, with the app in the background, and while something covers the room, no sensor is read. Where there are no shaders the plate stays as it is, with hands on the clock.

The pictures are computed by the program in `tool/r99_plates`; its README says how to render them again. Four things in the room are alive: the tower outside tells the real time, the rain in the window rises instead of falling, sand falls through the hourglass as long as a focus session runs, and at night the lamp on the object breathes (`R99Lamplight`): it gives up to a tenth less in the middle of its pool and a quarter at the rim, once in seven or eight seconds. What is left of that session stands beside the Focus tab. Both follow one `Countdown`, which also tells when the clock rests.

The sand is true: `R99Sand` shows as much of it above the neck as there is time left, from 25 pictures of the glass between full and empty (`bin/glass.dart`), and draws the falling grains over them. In a pause nothing falls. The glass on the plate itself is about a third full, so the sand first rises when a session starts and goes back when it ends. All of it rests while it is out of the picture, and with reduced motion.

## How it is applied

`StudyKingApp.build()` does three things when the style is active:

1. Uses `AppTheme.archive1999Theme()` for both brightnesses: "night" for dark mode, "paper" for light mode.
2. Sets `AppRadius.squareCorners`, so every shared radius resolves to zero.
3. Wraps the app in `R99Stage`, which paints the ground and plays the rewind.

The palette is a `ThemeExtension`, `R99Style`. Widgets that look different in 1999 ask for it, and get `null` in every other theme:

```dart
final archive = R99Style.maybeOf(context);
if (archive != null) return R99Heading(title: title, style: archive);
```

Change the theme first, a shared widget second (`MetricCard`, `EmptyStateWidget`, `LoadingIndicator`, `showConfirmationDialog`, the snackbar helpers and `DirectionalChevron` already know the style), and a single screen last.

| File | Contents |
|---|---|
| `lib/core/theme/app_ui_style.dart` | The styles and their storage keys |
| `lib/core/theme/r99_style.dart` | Palettes, type and motion values |
| `lib/core/theme/r99_theme.dart` | Component themes |
| `lib/core/theme/r99_shapes.dart` | Broken hairline, open frame, tab, tray, the printer's marks, navigation mark |
| `lib/core/widgets/r99/r99_room.dart` | The room, its camera and its living parts |
| `lib/core/widgets/r99/r99_anchor.dart` | Where clock, window and bars are in the plates |
| `lib/core/widgets/r99/r99_rewind.dart` | The way into the interface |
| `lib/core/widgets/r99/r99_tower.dart` | The clock on the tower from close by |
| `lib/core/widgets/r99/r99_pane.dart` | Rain and drops on the pane before it |
| `lib/core/widgets/r99/r99_behind.dart` | The wall behind the object, and the object without its wall |
| `lib/core/widgets/r99/r99_surroundings.dart` | What the room knows of the world around it |
| `lib/core/widgets/r99/r99_minutes.dart` | The clock of the device, for all that shows the time |
| `lib/core/utils/sun.dart`, `time_zone_places.dart` | Where the sun stands, and where a time zone is |
| `lib/core/widgets/r99/r99_conductor.dart` | The beat on which a change starts |
| `lib/core/widgets/r99/r99_morph.dart` | The object on the plinth and how it becomes the next one |
| `lib/core/widgets/r99/r99_film.dart` | Reading, decoding and keeping the films |
| `lib/core/widgets/r99/r99_spring.dart` | The springs that move things |
| `lib/core/widgets/r99/r99_give.dart` | How an object gives way to a finger and to the ground |
| `lib/core/widgets/r99/r99_landing.dart` | Shadow, dust and light when it lands |
| `lib/core/widgets/r99/r99_picture.dart` | Decoding one frame; `r99_picture_web.dart` does it in a browser, beside the main thread |
| `lib/core/widgets/r99/r99_page_turn.dart` | The change between tabs, and the place each tab has in the room |
| `lib/core/widgets/r99/r99_cover.dart` | Tells the room whether a page lies over Home, and how far Home is scrolled |
| `lib/core/widgets/r99/r99_sand.dart` | The sand of a running session |
| `lib/core/utils/countdown.dart` | What is left of a session, for everything that shows it |
| `lib/core/widgets/r99/r99_dusk.dart` | The shade beside a sheet |
| `lib/core/theme/r99_han.dart` | The Chinese print, loaded when the app is in Chinese |
| `lib/core/widgets/r99/r99_cloth.dart` | Book cloth, and what the lamp does to things that lie on the page |
| `lib/core/widgets/r99/r99_press.dart` | What a button is made of, and how it gives way |
| `lib/core/widgets/r99/r99_print.dart` | Poster title, ticket, star link, week ruler |
| `lib/core/widgets/r99/r99_ledger.dart` | Numbered rows, large figures, stamp, count ring, choice mark |
| `lib/core/widgets/r99/r99_paper.dart` | Paper sheets, the notice band |
| `lib/core/widgets/r99/r99_nav.dart` | Navigation rail |
| `lib/features/dashboard/presentation/widgets/archive_cover.dart` | Home cover |
| `lib/features/settings/presentation/widgets/experimental_ui_section.dart` | The setting |

## Buttons

There are two materials, and most controls have none.

- **Book cloth on board** for what one does next: filled and elevated buttons, floating ones and the stub of the ticket. The threads are drawn at the pixels of the screen, uneven in width and tone, and faint enough that a button is one plain colour from across the room. Below 40 px of height there are none.
- **The mark of a printing plate** for the second choice: outlined buttons are pressed into the page, with shade under the near wall and a lit lip on the far side.
- Text and icon buttons, links and checkboxes are ink. A tab has light on its upper edge, and a group of choices lies in a shallow tray.

The lamp is up on the left for all of them: light only on the upper and left edges, shadows down to the right. No gloss, no light all round, no stitches.

Under a finger the cloth goes down onto its board within 60 ms, and it stays there for at least 90 ms, so that a quick tap can be seen; then it comes back in 180 ms without overshooting. Its shadow goes and a dark gap opens over it. Nothing around it moves. Without motion the state changes and nothing travels. The focus is a ring outside the button, and what is out of use is a hatched blank.

The theme puts all this into every button (`R99Press`, through `ButtonStyle.backgroundBuilder`). A button is cut out along its shape, so the shape reaches further than the button (`R99ReachBorder`), and a plain `backgroundColor` or `side` would fill that room. Give a button colours of its own with `R99Press.on(context, FilledButton.styleFrom(…))`; `test/architecture/r99_button_colour_guard_test.dart` checks this. For a floating button use `R99Floating`. `test/core/theme/r99_controls_test.dart` writes every control in every state, and a tap in steps, as pictures.

## Rules for new 1999 widgets

- No closed frames and no grid of tinted tiles. Content is separated by space, by `R99RuleBorder`, or by lying on paper.
- What the user acts on now is paper in the light: the ticket on Home, a flashcard, a question, a notice. One such object per screen. `R99Paper` sets its content in the daylight theme, so it is ink on paper by night too.
- Lists are ledgers: `R99LedgerRow`, with the value at the end of the line.
- Rust marks the current item, a primary action or a result. It is not a body text colour, and it covers no more than about a twentieth of a screen.
- At most one deliberate misprint per screen, on a title or the wordmark, never on content.
- `R99Type.voice` and `R99Type.micro` have no accented letters. They set fixed ornamental English only, hidden from assistive technology.
- Show real figures only. The tower clock tells the time and the cover shows the user's own reviews. A stamp or ring repeats a figure that is also printed.
- Buttons answer within 110 ms and choices within 220 ms; a page arrives within 600 ms and leaves in about a quarter of that. Curves start fast. The object on the plinth may take 1.5 s to change, because nobody has to wait for it. Pages turn on a hinge at their edge (`R99PageTurn`); nothing slides sideways, and two pages are never on screen together. When `MediaQuery.disableAnimationsOf` is true, nothing moves.
- Text must keep the contrast floors checked in `test/core/theme/r99_theme_test.dart`.

`test/features/r99_screens_test.dart` lays out every registered screen in this style at 375 and 1440 px, by night and by day. With `STUDYKING_SCREENSHOT_OUTPUT` set to a folder it also writes them there as pictures.

## Credits

Art direction and collaborative frontend work on this interface: **[@Zyyandrop](https://github.com/Zyyandrop)**.

The visual rules follow the **re1999-design** skill by Wendystar, <https://github.com/Wendystar0628/AI-All-Round-Bench/tree/77f0315e89535c2416559132444c9a2b9475d900/topics/%E5%AE%A1%E7%BE%8E%E5%85%A8%E8%83%BD/%E8%AE%BE%E8%AE%A1/re1999-design-skill>, at commit `77f0315e89535c2416559132444c9a2b9475d900`. That folder names no license, so nothing from it is copied into this repository: neither its text, nor its templates, nor its pictures.

All pictures are rendered and all marks are drawn by code written for StudyKing. No artwork, logo, name or other asset of any game is included, and StudyKing is not affiliated with one.

The typefaces are Bodoni Moda and Noto Serif SC, both under the SIL Open Font License 1.1. Of the second there are a Latin subset and one with 3,863 Chinese characters, which is loaded only when the app is in Chinese (`R99Han`); rarer characters come from the device. See `assets/fonts/README.md`. The italic and the small capitals come with the `flutter_math_fork` package, which the app already uses for formulas.
