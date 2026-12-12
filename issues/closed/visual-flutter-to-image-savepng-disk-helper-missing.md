# Missing disk-persistence helper in flutter_to_image: `compareImages` returns in-memory diff PNGs but nothing writes them to disk, so the §1.1 "visual diffs attached to issues" agent loop cannot emit issue attachments

Status: claimed by flutter-to-image-builder at 2026-10-20T07:24:14Z
## Vision ref

`docs/vision_next_term.md` §1.1:

> - Helpers: `renderWidgetToPng`, multi-locale matrix (`en`/`es`), light/dark,
>   phone/desktop widths, text-scale sweep.
> - Agent loop: visual diffs are attached to issues (`expected vs actual` PNG +
>   diff) so future UI work can be judged visually.

and §1.2 acceptance:

> - Package renders a representative screen to PNG in `flutter test` without
>   network/GPU; unit-tested itself (sizes, locales, themes).
> - Finder issues must cite `file:line` of the untested screen/widget and
>   propose the exact golden matrix to add.

## Closeness

DRIFTING. The package fully satisfies the *rendering* half of §1.1
(`renderWidgetToPng`, `renderScreenToPng`, multi-locale × width × theme matrix,
text-scale sweep, `compareImages` diff helper) and is unit-tested itself.
However, the *agent loop* half — "visual diffs are attached to issues
(`expected vs actual` PNG + diff)" — is **blocked**: `compareImages`
(`packages/flutter_to_image/lib/src/diff.dart:97`) returns an
`ImageComparisonResult` whose `diffPng`, `differingPixels`, etc. are held
entirely in memory. There is no package helper to persist these bytes (or any
rendered PNG) to the filesystem, so an agent/loop cannot emit the
`expected.png` / `actual.png` / `diff.png` attachments that §1.1 requires to
make visual regressions reviewable. The package docs even gesture at the
missing capability: `docs/development/visual-testing.md:302` comments
"Save result.diffPng + expected + actual as issue attachments" as if a save
step exists, but no such API is provided — a consumer must hand-roll `dart:io`
`File` writes in every visual-regression script.

## Severity

Medium — no broken user journey today (consumers fall back to
`matchesGoldenFile` + `--update-goldens`, or write their own file I/O), but it
directly stalls the §1 goal of letting agents "see the UI" and attach reviewable
diffs to issues. Every visual-regression / agent loop that wants to persist a
diff PNG reimplements the same `dart:io` boilerplate, and the package cannot be
the single source of truth for the "expected vs actual + diff" artifact
described in the vision.

## Affected area

- `packages/flutter_to_image/lib/` (public API surface — no file-write helper)
- `packages/flutter_to_image/test/` (no test for a save/persist helper)
- `docs/development/visual-testing.md` (references saving PNGs to disk but
  documents no API that performs it)

## Description

`compareImages` returns an `ImageComparisonResult` with `diffPng`
(`packages/flutter_to_image/lib/src/diff.dart:37`), `differingPixels`,
`totalPixels`, `percentDifferent`, `width`, `height`, `matches`. To turn this
into the "expected vs actual PNG + diff" artifacts the vision describes for issue
attachment, the bytes must be written to disk. Today a consumer must write:

```dart
import 'dart:io';
// ... after compareImages(...) ...
await File('issues/open/visual-foo_actual.png').create(recursive: true);
await File('issues/open/visual-foo_actual.png').writeAsBytes(actual);
await File('issues/open/visual-foo_diff.png').writeAsBytes(result.diffPng);
```

This pattern would be duplicated across every visual-regression script and the
agent loop. The package should own it: a `savePng(Uint8List bytes, String path)`
helper (plus an ergonomic `ImageComparisonResult.saveDiff(String path)`) so the
"attach diff to issue" workflow is a one-liner and the package is the single
source of truth for emitting reviewable visual artifacts.

`packages/flutter_to_image/lib/` contains **no** `dart:io` usage at all
(verified: `grep -rn "dart:io\|writeAsBytes\|File(" packages/flutter_to_image/lib/`
is empty), confirming the helper does not exist.

## Student impact

Agents and CI rely on visual tests to catch regressions (overflow, contrast,
stale-l10n, desktop width, RTL) and on reviewable diff PNGs to judge *which*
pixels changed when a regression is found. Without a package-level persistence
helper, every visual-regression harness reimplements fragile `dart:io` file
writing (often missing parent-dir creation or error handling), and the vision's
"attach expected vs actual + diff to issues" loop is not directly achievable
from the package alone — reviewers cannot see pixel diffs the way the vision
intends.

## Steps to reproduce (student journey)

1. An agent runs a visual regression: renders an `expected` screen PNG, makes a
   UI change, renders `actual`, and calls
   `compareImages(expected, actual)` (`packages/flutter_to_image/lib/src/diff.dart:97`).
2. The agent wants to attach `expected.png`, `actual.png`, and `diff.png` to the
   issue so a reviewer can judge the regression visually (vision §1.1 agent
   loop).
3. Search `packages/flutter_to_image/lib/` for any `save*`, `write*`, `toFile`,
   or `dart:io` symbol — none exists. The agent must hand-roll file writes in
   the test/script, outside the package.

## Expected per vision vs Actual in code

- **Expected:** `packages/flutter_to_image` exports a `savePng(Uint8List
  pngBytes, String path)` (and an `ImageComparisonResult.saveDiff(String path)`
  convenience) that writes valid PNG bytes to disk, creates parent directories
  as needed, and returns the path — so an agent can persist `expected`,
  `actual`, and `diff` PNGs to attach to an issue in one call per artifact.
- **Actual:** No such helper exists. `packages/flutter_to_image/lib/` has no
  `dart:io` usage; `packages/flutter_to_image/lib/src/diff.dart` exposes
  `compareImages` returning in-memory `ImageComparisonResult` only;
  `docs/development/visual-testing.md:302` references "Save result.diffPng +
  expected + actual as issue attachments" with no implementing API.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/flutter_to_image.dart:1-15` — barrel file
  exports `diff.dart`, `renderer.dart`, `golden_matrix.dart`; no file-IO module.
- `packages/flutter_to_image/lib/src/diff.dart:97-236` — `compareImages`
  returns `ImageComparisonResult` (diffPng, differingPixels, totalPixels,
  percentDifferent, width, height, matches) purely in memory; no `saveDiff`.
- `packages/flutter_to_image/lib/src/renderer.dart:279-375` —
  `renderScreenToPng`/`renderWidgetToPng` return `Uint8List` only; no persist.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:72-105,232-267` — matrix
  helpers return `Map<String, Uint8List>`; no writer to disk.
- `packages/flutter_to_image/test/diff_test.dart` — tests `compareImages`
  comparison logic but never persists bytes to disk.
- `docs/development/visual-testing.md:245-316` — `compareImages` section says
  "Save result.diffPng + expected + actual as issue attachments" (`@302`) with
  no API to perform it.

## Solidification criteria

1. `packages/flutter_to_image` exports a top-level
   `savePng(Uint8List pngBytes, String path)` that writes the bytes to `path`,
   creating parent directories recursively, and returns the `String` path (or
   throws `StateError` on failure).
2. `ImageComparisonResult` gains an ergonomic `saveDiff(String path)` that
   persists `diffPng` (delegating to `savePng`).
3. The package's own test suite includes a **unit test**
   (`test/file_io_test.dart`, plain `test()`, not `testWidgets`) verifying that
   `savePng` writes a valid file with identical bytes, creates nested parent
   directories, returns the path, and that `ImageComparisonResult.saveDiff`
   writes the diff PNG — all without Hive I/O and using `/tmp` (not the repo).
4. `docs/development/visual-testing.md` documents `savePng` / `saveDiff` and the
   "attach diff to issue" workflow (expected vs actual + diff PNGs), citing the
   new API.
5. `flutter analyze` in the package root is clean.
6. `flutter test` in the package root passes (existing + new tests).

Proposed exact helper signature + path convention for the saved artifacts:

```dart
String savePng(Uint8List pngBytes, String path)
// e.g. savePng(diffPng, 'issues/open/visual-foo_diff.png')
```

