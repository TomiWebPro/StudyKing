# visual-flutter-to-image: persist-from-golden-map helper missing

Status: claimed by tomi at 2026-10-24T07:11:34Z
Vision ref: `docs/vision_next_term.md` §1.1 — "deterministic: seeded, font-stable,
golden-friendly; output path convention `test/goldens/<screen>_<locale>_<width>.png`"
and the agent-loop pattern where golden PNGs are produced and then persisted so
they can be reviewed / attached as artifacts.

Closeness: DRIFTING — `renderGoldenMatrix`, `renderScreenGoldenMatrixFull`, and
similar helpers return `Map<String, Uint8List>` (path → bytes) but offer no
one-liner to persist every entry to disk. Callers must hand-roll a `for` loop
over `.entries` calling `savePng` per cell, repeating boilerplate across
every golden test file.

Severity: MINOR
Affected area: `packages/flutter_to_image/lib/src/golden_matrix.dart`
Description: Golden-matrix helpers return an in-memory map of golden-path →
PNG bytes. Every caller must manually iterate and call `savePng(path, bytes)`
per entry. A convenience method reduces boilerplate and prevents callers from
forgetting to persist any cell (which produces silent test regressions when
goldens are generated but never written).

Solidification criteria:
- `saveGoldenPathBytes(Map<String, Uint8List>, {required String dir})` renders
  every map entry via `savePng` under a single directory, creates parent dirs,
  returns `Map<String, String>` (original path → actual absolute/relative path
  returned by `savePng`). Empty map returns empty map. Errors are logged
  (never re-thrown) so one bad path does not abort the entire matrix.
- Unit tested: empty input → empty output; non-empty input writes each entry;
  all paths start with given dir; error-per-entry is swallowed with logging.
- Widget tested: verify that a matrix result of size N produces exactly N files
  under the target dir via `flutter_test` binding + `dart:io` sync write
  (same pattern as existing `file_io_test.dart`).

Student impact: agents and CI pipelines that regenerate goldens today must
hand-roll persistence loops; a missing `savePng` call silently drops a golden
and causes confusion later. One API call closes this gap.

Steps to reproduce: none — this is a missing capability. Existing golden tests
work around it with manual `for` loops (see e.g.
`test/features/dashboard/presentation/dashboard_screen_golden_test.dart:70`).

Expected per vision vs Actual in code:
- Expected: golden matrix generates path→bytes; one call saves them all.
- Actual: callers iterate entries and call `savePng` individually, duplicating
  logic and risking omission.

Code analysis: `golden_matrix.dart` declares return type
`Future<Map<String, Uint8List>>` everywhere. `file_io.dart` provides `savePng`
but no wrapper that threads paths through.
