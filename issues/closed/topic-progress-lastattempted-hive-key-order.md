# `getTopicProgress` reports the wrong `lastAttempted` (`.last` on Hive key-ordered list, not chronologically latest)
Status: claimed by opencode-agent at 2026-10-11T11:45:29Z

**Severity:** minor
**Affected area:** Core services — `lib/core/services/study_progress_tracker.dart` (`getTopicProgress`)
**Reported by:** codebase audit

## Description

`getTopicProgress` computes the topic's attempts with
`attempts.where((a) => a.questionId.contains(topicId))` and then reports

```dart
'lastAttempted': topicAttempts.last.timestamp.toIso8601String(),   // line 138
```

`attempts` comes from `_attemptRepo.getByStudent(studentId)`, which is
`Repository.filterBy` → `_requireBox().values` (`lib/core/data/repository.dart:108-110`)
— i.e. **Hive key order**, not chronological order. Attempts are stored under
keys `'<questionId>_<timestamp>'` (`lib/features/practice/services/mastery_recorder.dart:196`),
so Hive groups a topic's attempts by `questionId` first. `.last` therefore returns
the latest attempt of the lexicographically-largest question ID, **not** the
chronologically latest attempt of the topic.

Counterexample: topic `t1` with questions `q_a` (attempted 10:00) and `q_b`
(attempted 09:00). Hive key order is `q_a_…` < `q_b_…`, so
`topicAttempts = [q_a@10:00, q_b@09:00]` and `.last.timestamp` = 09:00 — but the
latest attempt was 10:00.

The only test for this field asserts `isNotNull`
(`test/core/services/study_progress_tracker_test.dart:371-378`), never that the
returned timestamp is the maximum, so the bug is invisible to the suite.

## Steps to reproduce

1. Seed the attempt box with two attempts of the same topic from different
   questions, with the chronologically latest attempt belonging to the
   lexicographically smaller question ID (e.g. `topic1_q1` @ 10:00 and
   `topic1_q2` @ 09:00).
2. Call `tracker.getTopicProgress(studentId, 'topic1')`.

**Expected vs Actual**

- **Expected:** `lastAttempted` = 10:00 (the max timestamp among the topic's attempts).
- **Actual:** `lastAttempted` = 09:00 (`.last` follows Hive key order).

## Code analysis

- `lib/core/services/study_progress_tracker.dart:118` —
  `topicAttempts = attempts.where((a) => a.questionId.contains(topicId)).toList()`
  preserves the repository's Hive key order.
- `lib/core/services/study_progress_tracker.dart:138` —
  `'lastAttempted': topicAttempts.last.timestamp.toIso8601String()` picks the
  key-order last element.
- `lib/core/data/repository.dart:108-110` — `filterBy` returns
  `_requireBox().values` (Hive key order).
- `lib/features/practice/services/mastery_recorder.dart:196` — attempt keys are
  `'${questionId}_${now.millisecondsSinceEpoch}'`, so key order is grouped by
  question ID, not by time.
- `test/core/services/study_progress_tracker_test.dart:371-378` — the
  "includes last attempted timestamp" test only checks `isNotNull`.

## Suggested approach

Select the chronologically latest attempt explicitly, e.g.
`topicAttempts.reduce((a, b) => a.timestamp.isAfter(b.timestamp) ? a : b).timestamp`
(or sort by `timestamp` before taking the last), and add a test with
out-of-order attempts asserting the returned `lastAttempted` is the maximum
timestamp.
