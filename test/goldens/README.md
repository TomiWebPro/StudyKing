# Golden PNGs (local, untracked)

`*.png` in this folder (and subfolders) are generated local visual test
baselines. They are intentionally ignored by git; regenerate them with
`flutter test --update-goldens` from the repository root.

`SHA256SUMS` is the one committed file in this folder: it records the SHA-256
hash of every golden PNG, relative to this directory. Commit only that manifest
when the goldens change; CI regenerates the same PNGs and fails unless every
hash matches.

```powershell
# After regenerating local golden PNGs:
python scripts/golden_hashes.py write   # update test/goldens/SHA256SUMS
python scripts/golden_hashes.py check   # verify local PNGs match it
```

The manifest covers baseline PNGs produced by `flutter test --update-goldens`.
The `widgets/r99/` control gallery and 1999/2077 notice images are export-only
screenshots from `scripts/generate_screenshots.ps1`, not baseline fixtures.

## Layout

Widget-only captures and full user-facing screen captures live in separate
root folders:

| Folder | What it covers |
|---|---|
| `widgets/` | Isolated widget/component fixtures only: shared widgets, dashboard widgets, practice mode grid, lesson navigation, visual widgets (`en`/`es`, light/dark, text scales, RTL where applicable) |
| `widgets/r99/` | 1999 interface button/control states exported by `r99_controls_test.dart` |
| `screens/` | Full user-facing screens: screen registry matrix, per-screen suites, visual states and overlays (`en`/`es`, light/dark, 1.0x/1.5x/2.0x text, phone/tablet/desktop, RTL where applicable) |
| `screens/themes/r99/` | 1999 interface across every registered screen and app tab, `en`/`es`, light/dark, phone/tablet/desktop + 1.5x/2.0x phone sweep |
| `screens/themes/n77/` | 2077 interface, same matrix |
| `screens/languages/` | Chinese (`zh`) and German (`de`) across every registered screen in standard/1999/2077 styles at phone/tablet/desktop |
| `screens/settings/` | High contrast, bold text, large touch targets, reduce motion, font size 24 across the main tabs/settings/profile in `en`/`es` |
| `screens/flows/` | Full-viewport flows: responsive screen viewports (`responsive/`), onboarding (`onboarding/`) and popups (`popups/`) |

Full-screen widgets that happen to live in `lib/core/widgets/` (for example
`not_found_screen`, `splash_screen`, `restart_required_screen` and the
full-screen `live_voice_dialog`) are written under `screens/`.

Viewport PNG pixel sizes:

- Phone `390x844` @3x -> `1170x2532` (landscape `844x390` -> `2532x1170`)
- Tablet `1024x1366` @2x -> `2048x2732`
- Desktop `1440x900` @2x -> `2880x1800`

## Regenerate

```powershell
# Everything (slow; takes several minutes)
./scripts/generate_screenshots.ps1
# Or update golden baselines in place:
flutter test --update-goldens test/features/screen_golden_matrix_test.dart `
  test/features/responsive_golden_test.dart `
  test/features/onboarding_flow_golden_test.dart `
  test/features/popup_golden_test.dart `
  test/features/languages_screens_test.dart `
  test/features/r99_screens_test.dart `
  test/features/n77_screens_test.dart `
  test/features/visual_settings_golden_test.dart `
  test/features/visual_states_golden_test.dart
```

Add every `*_golden_test.dart` file for the per-screen/widget suites as well.
Then run `python scripts/golden_hashes.py write` and commit the updated
`test/goldens/SHA256SUMS` (never commit the PNGs).

`./scripts/generate_screenshots.ps1` exports a review copy under
`build/screenshots/<timestamp>/` preserving the `widgets/` and `screens/`
folder layout above.

See `docs/development/visual-testing.md` for the full matrix, guards and
review guidance.
