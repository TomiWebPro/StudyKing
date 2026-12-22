# Experimental mode and the 1999 interface

Settings > Interface Style has an **Experimental Mode** switch. While it is on, the user can pick an interface style: **Standard**, or **1999**, one lamp-lit study room at the end of the century, seen by night or by day. Only the presentation changes. No study data, routes, names or behaviour depend on the style.

## Settings

| Field | Type | Meaning |
|---|---|---|
| `SettingsBox.experimentalModeEnabled` | `bool` | Shows the style choices and lets them take effect |
| `SettingsBox.uiStyle` | `String` | `AppUiStyle.storageKey`: `standard` or `1999` |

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

On a *sheet* the camera turns until the plinth stands in a strip beside the navigation, and the page is read on plain ground at its side. Below 1240 px there is no strip: the figure only shows through behind the title. Pushed pages stand on a bare wall (`R99Ground`).

The pictures are computed by the program in `tool/r99_plates`; its README says how to render them again. Two things in the room are alive: the tower outside tells the real time, and the rain in the window rises instead of falling. Both rest while the window is out of the picture, and with reduced motion.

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
| `lib/core/theme/r99_shapes.dart` | Broken hairline, open frame, printed button, navigation mark |
| `lib/core/widgets/r99/r99_room.dart` | The room, its camera and its living parts |
| `lib/core/widgets/r99/r99_print.dart` | Poster title, ticket, star link, week ruler |
| `lib/core/widgets/r99/r99_ledger.dart` | Numbered rows, large figures, stamp, count ring, choice mark |
| `lib/core/widgets/r99/r99_paper.dart` | Paper sheets, the notice band, the change between tabs |
| `lib/core/widgets/r99/r99_nav.dart` | Navigation rail |
| `lib/features/dashboard/presentation/widgets/archive_cover.dart` | Home cover |
| `lib/features/settings/presentation/widgets/experimental_ui_section.dart` | The setting |

## Rules for new 1999 widgets

- No closed frames and no grid of tinted tiles. Content is separated by space, by `R99RuleBorder`, or by lying on paper.
- What the user acts on now is paper in the light: the ticket on Home, a flashcard, a question, a notice. One such object per screen. `R99Paper` sets its content in the daylight theme, so it is ink on paper by night too.
- Lists are ledgers: `R99LedgerRow`, with the value at the end of the line.
- Rust marks the current item, a primary action or a result. It is not a body text colour, and it covers no more than about a twentieth of a screen.
- At most one deliberate misprint per screen, on a title or the wordmark, never on content.
- `R99Type.voice` and `R99Type.micro` have no accented letters. They set fixed ornamental English only, hidden from assistive technology.
- Show real figures only. The tower clock tells the time and the cover shows the user's own reviews. A stamp or ring repeats a figure that is also printed.
- Buttons answer within 110 ms and choices within 220 ms; a page arrives within 600 ms and leaves in about a quarter of that. Curves start fast. Tabs fade through and never slide sideways. When `MediaQuery.disableAnimationsOf` is true, nothing moves.
- Text must keep the contrast floors checked in `test/core/theme/r99_theme_test.dart`.

`test/features/r99_screens_test.dart` lays out every registered screen in this style at 375 and 1440 px, by night and by day. With `STUDYKING_SCREENSHOT_OUTPUT` set to a folder it also writes them there as pictures.

## Credits

The visual rules follow the **re1999-design** skill by Wendystar, <https://github.com/Wendystar0628/AI-All-Round-Bench/tree/77f0315e89535c2416559132444c9a2b9475d900/topics/%E5%AE%A1%E7%BE%8E%E5%85%A8%E8%83%BD/%E8%AE%BE%E8%AE%A1/re1999-design-skill>, at commit `77f0315e89535c2416559132444c9a2b9475d900`. That folder names no license, so nothing from it is copied into this repository: neither its text, nor its templates, nor its pictures.

All pictures are rendered and all marks are drawn by code written for StudyKing. No artwork, logo, name or other asset of any game is included, and StudyKing is not affiliated with one.

The typefaces are Bodoni Moda and a Latin subset of Noto Serif SC, both under the SIL Open Font License 1.1. See `assets/fonts/README.md`. The italic and the small capitals come with the `flutter_math_fork` package, which the app already uses for formulas.
