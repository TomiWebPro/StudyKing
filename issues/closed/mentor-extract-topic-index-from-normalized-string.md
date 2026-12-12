# MentorService._extractTopic slices the original string at an index computed from the normalized string

## Severity
Medium — corrupted topic title in schedule proposals; wrong lesson selected for reschedule.

## Affected area
Mentor — `lib/features/mentor/services/mentor_service.dart` (`_extractTopic`)

## Description
`_extractTopic` matches keywords against the **normalized** message (`message.normalized` = `trim().toLowerCase()`, `lib/core/utils/string_extensions.dart:2`) but then slices the **original** message using the index found in the normalized string:

```dart
final lower = message.normalized;                       // :284
...
final idx = lower.indexOf(kw);                          // :287
if (idx != -1) {
  final after = message.substring(idx + kw.length);     // :289 — original string, normalized index
```

`trim()` shortens the string when the message has leading whitespace, so every index in `lower` is shifted left by the number of removed leading characters. Slicing the original at that index lands inside the keyword (or at the wrong offset) and returns a corrupted topic. The keywords all end with a trailing space (`MentorKeywords.extractKeywordsByLocale`, `lib/features/mentor/services/mentor_keywords.dart:4-9`, e.g. `'learn '`), which masks the off-by-trim for exactly **one** leading space (the slice lands on the keyword's own trailing space, which `trim()` then removes), but any message with **two or more** leading whitespace characters produces a wrong topic.

Trace with `message = "  I want to learn calculus"` (2 leading spaces):
- `lower = "i want to learn calculus"`, `idx('learn ') = 10`
- `message.substring(10 + 6) = message.substring(16) = "n calculus"` → topic `"n calculus"` instead of `"calculus"`.

The same defect exists in both keyword loops (`:287-291` and `:296-300`). `toLowerCase()` can additionally change string length for some Unicode characters (e.g. `'İ'`), shifting indices even without leading whitespace.

Consequences:
- Schedule intent (`:347-349`): the corrupted title goes into `_scheduleHandler.extractScheduleProposal(topicTitle, ...)` — the confirmation proposal shown to the student names a mangled topic.
- Reschedule intent (`:356-369`): the corrupted title is matched against scheduled lessons' `topicTitle`/`topicId`; the match fails, so `targetSession ??= lessons.first` silently picks the **first** lesson — the wrong lesson gets rescheduled.

## Steps to reproduce
1. Open the mentor chat and type a message with two or more leading spaces that contains a schedule keyword, e.g. `"  schedule a lesson to learn calculus"`.
2. Observe the schedule proposal's topic title (or, for `"  reschedule my calculus lesson"`, which lesson gets targeted).

**Expected vs Actual**

- **Expected:** topic extracted as `"calculus"`; the proposal/reschedule targets the correct topic/lesson.
- **Actual:** topic extracted as `"n calculus"` (or similar truncation); reschedule falls back to the first scheduled lesson.

## Code analysis
- `lib/features/mentor/services/mentor_service.dart:284` — `lower = message.normalized` (trim + lowercase).
- `lib/features/mentor/services/mentor_service.dart:287-291` — index from `lower`, slice on `message` (first loop).
- `lib/features/mentor/services/mentor_service.dart:296-300` — same mismatch in the topic-keywords loop.
- `lib/features/mentor/services/mentor_service.dart:347-349` — schedule-intent consumer (corrupted `topicTitle`).
- `lib/features/mentor/services/mentor_service.dart:356-369` — reschedule-intent consumer (failed match → `lessons.first` fallback).
- `lib/core/utils/string_extensions.dart:2` — `normalized => trim().toLowerCase()`.
- Sibling `_extractDurationMinutes` (`:307-330`) only regex-matches/parses digits inside `lower`, so it is unaffected.

## Suggested approach
Slice the same string the index came from. Simplest: `final trimmed = message.trim(); ... final after = trimmed.substring(idx + kw.length).trim();` (indices in `lower` align with `trimmed`, only the case differs). If preserving original casing matters, compute the offset `message.length - message.trim().length` and add it to `idx` before slicing `message`. Add unit tests for `_extractTopic` with 0, 1, 2+ leading spaces (and mixed-case keywords) asserting the extracted topic.
