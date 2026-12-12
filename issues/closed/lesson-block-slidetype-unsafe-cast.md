# `LessonBlock.fromJson` crashes backup import on non-int or out-of-range `slideType`

**Severity:** minor
**Affected area:** Lessons / settings backup — `lib/features/lessons/data/models/lesson_block_model.dart` (`LessonBlock.fromJson`), reached from `lib/features/settings/presentation/settings_screen.dart` (`_deserializeRecord`)
**Reported by:** codebase audit

## Description

`LessonBlock.fromJson` decodes the optional `slideType` with an unsafe cast and unguarded enum indexing:

```dart
slideType: json['slideType'] != null
    ? SlideType.values[json['slideType'] as int]
    : null,
```

- If `slideType` is not an `int` (e.g. the string `"3"` from a hand-edited or cross-version backup), `as int` throws `CastError`.
- If it is an `int` outside `SlideType.values`' range, the index throws `RangeError`.

This is reached during backup restore: `SettingsScreen._deserializeRecord` maps `HiveBoxNames.lessonBlocks` → `LessonBlock.fromJson(json)` (and `Lesson.fromJson` → nested `blocks` → `LessonBlock.fromJson`), so a single malformed block record aborts the whole import.

## Steps to reproduce

1. Export a backup, then edit one lesson-block record to set `"slideType": "2"` (string) or `"slideType": 99` (out of range).
2. Import the backup in Settings.

**Expected vs Actual**

- **Expected:** malformed `slideType` values are tolerated (fallback to `null`/default) so the rest of the backup imports; at most the single record is skipped with a logged warning.
- **Actual:** `CastError`/`RangeError` propagates from `LessonBlock.fromJson`, crashing/failing the import.

## Code analysis

- `lib/features/lessons/data/models/lesson_block_model.dart:83-86` — `SlideType.values[json['slideType'] as int]` — unsafe `as int` cast + unguarded index.
- `lib/features/settings/presentation/settings_screen.dart:1589-1590` — backup import routes `lessonBlocks` records through `LessonBlock.fromJson`.
- `lib/features/settings/presentation/settings_screen.dart:1563-1564` — `Lesson.fromJson` also nests `LessonBlock.fromJson` for the `lessons` box (line 68 of `lesson_model.dart`).
- Sibling models use safe patterns (e.g. `Question.fromJson` uses `as int?`/`??` defaults), which is the intended style.

## Suggested approach

Decode defensively: `final slideIndex = json['slideType'];` then `slideType: slideIndex is int && slideIndex >= 0 && slideIndex < SlideType.values.length ? SlideType.values[slideIndex] : null,`. Add unit tests for string-valued and out-of-range `slideType` asserting no throw and a null/default result.
