# i18n: `.normalized` applied to l10n string in InlinePracticeWidget causes corrupted localized display

## Severity
High — User-facing display bug

## Affected area
- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart` lines 236 and 272

## Description
The `.normalized` extension (defined in `lib/core/utils/string_extensions.dart:2` as `trim().toLowerCase()`) is being applied to localization strings (`l10n.correct`). This lowercases the localized label text, producing incorrect display output.

The affected snippets:
```dart
// Line 236
Text('${formatDecimal(_correctCount.toDouble(), l10n.localeName, minFractionDigits: 0)} / ${formatDecimal(_questions.length.toDouble(), l10n.localeName, minFractionDigits: 0)} ${l10n.correct.normalized}',
```

```dart
// Line 272
Text('$_correctCount ${l10n.correct.normalized}',
```

The `.normalized` convention from AGENTS.md is intended for normalizing **user input** (for search/comparison), not for localized display strings. Applying it to `l10n.correct` will produce unexpected results in:
- Any language where the localized word starts with a capital letter (the first character is stripped)
- Languages with complex case mapping (e.g., Turkish `İ` → `i` handling)
- Display consistency across locales

## Steps to reproduce
1. Open the Focus Mode screen and start an inline practice session.
2. Complete enough questions to show the accuracy counter (line 272 path).
3. Finish the session to see the complete feedback card (line 236 path).
4. Change app locale to Spanish, French, or any locale where the localized translation of "Correct" has different casing.
5. Observe that the localized text appears fully lowercased (e.g., "correct" becomes "correct") instead of preserving original casing.

## Expected vs Actual
| | Expected | Actual |
|---|---|---|
| Display | Localized text shown with its natural casing (e.g., "Correcto", "Correct", "Richtig") | Text is fully lowercased (e.g., "correcto", "correct", "richtig") |

## Code analysis
- `lib/core/utils/string_extensions.dart:2` defines `String get normalized => trim().toLowerCase();` — this is designed for input normalization, not output formatting.
- `lib/core/utils/number_format_utils.dart` provides locale-aware formatting helpers; the same file's `formatPercent()` etc. demonstrate the correct pattern.
- No other part of the codebase applies `.normalized` to l10n strings — this appears to be a mistake.
- The fix is straightforward: remove `.normalized` from both occurrences and use `l10n.correct` directly.

## Suggested approach
Remove `.normalized` from lines 236 and 272 in `inline_practice_widget.dart`:
```dart
// Before:
Text('... ${l10n.correct.normalized}', ...)
// After:
Text('... ${l10n.correct}', ...)
```

## Notes
This is a pure logic/display bug, not a convention-violation-only issue. It actively produces incorrect output at runtime.
