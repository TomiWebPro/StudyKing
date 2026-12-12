# Syllabus Switch Parser: Raw-String RegExp Patterns Never Interpolate — Structured Phrasing Is Dead Code

**Severity:** moderate
**Affected area:** Teaching — Multi-Syllabus Tutor Conversation
**Reported by:** codebase audit

## Description

The three natural-language structured-phrasing RegExp patterns in `_parseNaturalLanguage` are written as raw strings (`r'...'`) that contain `${_escapedMatchPattern(matchedTitle)}` interpolation. Dart does not perform string interpolation inside raw strings, so each pattern's source literally contains the text `${_escapedMatchPattern(matchedTitle)}` and can never match real input.

Consequences:

1. The structured-phrasing detection ("to Math", "Math syllabus", "Math please") is dead code — it never fires, so only the explicit-verb path (switch/change/select/use) and command forms can trigger a syllabus switch.
2. `_escapedMatchPattern` is never referenced, producing the analyzer warning `unused_element` at `syllabus_switch_parser.dart:118`, which violates the repo's zero-unresolved-analysis-warnings expectation.

## Steps to reproduce

1. Run `flutter analyze` → `warning: The function '_escapedMatchPattern' isn't used (unused_element) at lib/features/teaching/services/syllabus_switch_parser.dart:118`.
2. With syllabus titles `['Math']`, call `SyllabusSwitchParser.parse('to Math', availableTitles: ['Math'])` → `matched: false`.
3. Repeat with `'Math syllabus'` and `'Math please'` → all `matched: false`.
4. `'switch to Math'` still matches (explicit-verb path, lines 93-98), which masks the dead patterns during manual testing.

## Expected vs Actual

- **Expected:** "to Math" / "with Math" / "Math syllabus" / "Math please" switch the syllabus; `flutter analyze` is clean.
- **Actual:** none of the structured phrases match; `_escapedMatchPattern` is unused; `flutter analyze` reports `unused_element`.

## Code analysis

- `lib/features/teaching/services/syllabus_switch_parser.dart:103-105` — three `RegExp(r'...${_escapedMatchPattern(matchedTitle)}...')` raw strings; the `${...}` interpolation is inert inside `r'...'`.
- `lib/features/teaching/services/syllabus_switch_parser.dart:118-124` — `_escapedMatchPattern` defined but never invoked (analyzer: `unused_element`).
- Empirically verified with a standalone Dart script: the compiled pattern source is the literal `\b(to|with|for|about)\s+${_escapedMatchPattern(title)}\b` and `hasMatch('to Math')` returns `false`; the same expression without the `r` prefix compiles to `\b(to|with|for|about)\s+Math\b` and matches.
- `test/features/teaching/services/syllabus_switch_parser_test.dart` only covers explicit-verb cases, so the full suite passes despite the dead patterns.
- Distinct from `issues/open/syllabus-switch-substring-no-intent.md`, which reports the substring-matching design itself; this issue is the raw-string bug in the in-progress structured-phrasing fix (uncommitted working-tree change to this file).

## Suggested approach

1. Remove the `r` prefix and escape backslashes, e.g. `RegExp('\\b(to|with|for|about)\\s+${_escapedMatchPattern(matchedTitle)}\\b')` (likewise for the other two patterns), so the interpolation actually executes.
2. Add unit tests in `test/features/teaching/services/syllabus_switch_parser_test.dart` for "to \<title\>", "\<title\> syllabus", and "\<title\> please" cases, including a title containing regex-special characters (e.g. `Math 101 (Honors)`) to exercise `_escapedMatchPattern`.
