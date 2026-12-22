# Experimental mode and the 1999 interface

Settings > Interface Style has an **Experimental Mode** switch. While it is on, the user can pick an interface style: **Standard**, or **1999**, a dark, rainy, end-of-the-century look with a clock tower, film grain and Didone type. Only the presentation changes. No study data, routes or behaviour depend on the style.

## Settings

| Field | Type | Meaning |
|---|---|---|
| `SettingsBox.experimentalModeEnabled` | `bool` | Shows the style choices and lets them take effect |
| `SettingsBox.uiStyle` | `String` | `AppUiStyle.storageKey`: `standard` or `1999` |

Read `SettingsBox.effectiveUiStyle`, not `uiStyle`: it returns `standard` while experimental mode is off. The picked style is kept, so turning the mode back on restores it. Unknown stored values fall back to `standard`. Both fields are part of the backup format.

High contrast always wins. While it is on, the app uses the high contrast themes and the settings section says why the 1999 style is not showing.

## How it is applied

`StudyKingApp.build()` does three things when the style is active:

1. Uses `AppTheme.archive1999Theme()` for both brightnesses: "night" for dark mode, "paper" for light mode.
2. Sets `AppRadius.squareCorners`, so every shared radius resolves to zero.
3. Wraps the app in `R99Stage`, which paints the backdrop and plays the rewind.

The palette is a `ThemeExtension`, `R99Style`. Widgets that look different in 1999 ask for it, and get `null` in every other theme:

```dart
final archive = R99Style.maybeOf(context);
if (archive != null) return R99Heading(title, style: archive);
```

Prefer theme changes over such branches. Today only `SectionHeader`, the settings sections, the dashboard cover, the navigation rail and the chart colours branch.

| File | Contents |
|---|---|
| `lib/core/theme/app_ui_style.dart` | The styles and their storage keys |
| `lib/core/theme/r99_style.dart` | Palettes, type and motion values |
| `lib/core/theme/r99_theme.dart` | Component themes |
| `lib/core/theme/r99_shapes.dart` | Cut-corner border, navigation mark, slider thumb |
| `lib/core/widgets/r99/` | Backdrop, rain, clock dial, city scene, rewind, headings |
| `lib/features/dashboard/presentation/widgets/archive_cover.dart` | Dashboard cover |
| `lib/features/settings/presentation/widgets/experimental_ui_section.dart` | The setting |

## Rules for new 1999 widgets

- Corners are square, with at most one cut corner per surface. Use `AppRadius` getters or `AppRadius.resolve()`, never a literal radius.
- Rust marks the current item, a primary action or a rule under a heading. It is not a body text colour.
- Show real figures only. The tower clock tells the time and the cover shows the user's own reviews.
- Motion is a fade with a small shift. When `MediaQuery.disableAnimationsOf` is true the rain stands still and the rewind is skipped.
- Text must keep the contrast floors checked in `test/core/theme/r99_theme_test.dart`.

## Credits

The visual rules and starting colour values are adapted from the **reverse1999-ui-skill** project, <https://github.com/vemiy/reverse1999-ui-skill>, commit `6e330db60a1f7baf9163eb66fd373397acb981be`. All drawings are painted in code for StudyKing. No artwork, logo, name or other asset of any game is included, and StudyKing is not affiliated with one.

The project is used under this license:

```text
MIT License

Copyright (c) 2026 re1999-ui contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The typeface is Bodoni Moda, under the SIL Open Font License 1.1. See `assets/fonts/README.md`.
