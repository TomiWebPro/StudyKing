# ReadinessScorer caches mastery data for the app's lifetime and never refreshes it

## Severity
Medium — practice question selection uses stale mastery data after every completed session until the app is restarted.

## Affected area
Practice — `lib/features/practice/services/readiness_scorer.dart` (`_ensureDataLoaded`); wired as a singleton in `lib/features/practice/providers/practice_providers.dart`

## Description
`ReadinessScorer` lazily loads topic/question mastery into in-memory maps and guards the load with a `_dataLoaded` flag that is set once and **never reset**:

```dart
Map<String, MasteryState> _topicMasteryMap = {};
Map<String, QuestionMasteryState> _questionMasteryMap = {};
bool _dataLoaded = false;                                  // :24-26

Future<void> _ensureDataLoaded() async {
  if (_dataLoaded || _loading) return;                     // :68 — permanent after first load
  ...
  _dataLoaded = true;                                      // :90
}
```

`readinessScorerProvider` is a plain (non-`autoDispose`) `Provider` (`practice_providers.dart:82-89`), so the same `ReadinessScorer` instance lives for the whole app run, and `scoreQuestions` (`:98-134`) reads the cached maps. There is no public `refresh`/`invalidate` method — the cache can never be refreshed.

Mastery data changes during the app run: every completed practice/exam/tutor/inline session calls `MasteryRecorder.recordAttempt` (`practice_session_screen.dart:335`, `exam_session_screen.dart:245`, `tutor_service.dart:271`, `inline_practice_widget.dart:163`) → `MasteryGraphService.recordAttempt` (`lib/core/services/mastery_graph_service.dart:97`), which persists updated `MasteryState`/`QuestionMasteryState` to Hive. The scorer's maps still hold the pre-session values.

Consequence: `scoreQuestions` — which orders questions by `reviewUrgency`, `readinessScore`, `lastAttempt` and confidence (`:187-233`) — keeps using pre-session mastery for the rest of the app run. Example: a student completes a session in which they struggle with a topic (mastery/urgency updated in Hive); the next practice session, weak-areas card, or mentor-created practice session still scores that topic with the old (higher readiness / lower urgency) values, so urgent questions are deprioritized and the spaced-repetition ordering is wrong until the app is restarted.

Callers affected: `practice_screen.dart:332,414,529`, `create_practice_session_tool.dart:236,284,334`, `topic_detail_screen.dart:92`, `weak_areas_card.dart:130,172`.

## Steps to reproduce
1. Start the app and open any practice/weak-areas surface (loads mastery into the scorer's cache).
2. Complete a practice session that updates mastery for some topics (recordAttempt).
3. Open another practice session / weak-areas card without restarting the app.

**Expected vs Actual**

- **Expected:** question scores reflect the mastery state as of the latest recorded attempts.
- **Actual:** scores use the mastery snapshot from the first load; updates recorded during the app run are invisible until restart.

## Code analysis
- `lib/features/practice/services/readiness_scorer.dart:24-26` — mastery maps + `_dataLoaded` flag.
- `lib/features/practice/services/readiness_scorer.dart:67-96` — `_ensureDataLoaded` early-returns once `_dataLoaded` is true; no reset anywhere in the class.
- `lib/features/practice/services/readiness_scorer.dart:98-134` — `scoreQuestions` consumes the cached maps.
- `lib/features/practice/providers/practice_providers.dart:82-89` — `readinessScorerProvider` (non-autoDispose → app-lifetime singleton).
- `lib/features/practice/services/mastery_recorder.dart:52,208` and `lib/core/services/mastery_graph_service.dart:97` — mastery is updated mid-run via `recordAttempt`.
- Callers: `lib/features/practice/presentation/screens/practice_screen.dart:332,414,529`; `lib/features/mentor/services/tools/create_practice_session_tool.dart:236,284,334`; `lib/features/dashboard/presentation/screens/topic_detail_screen.dart:92`; `lib/features/dashboard/presentation/widgets/weak_areas_card.dart:130,172`.

## Suggested approach
Either (a) drop the cache and load mastery on every `scoreQuestions` call (the maps are small and the callers are user-initiated), or (b) keep the cache but add an `invalidate()` that clears `_dataLoaded` and have `MasteryRecorder`/the attempt-recording providers call it after a successful `recordAttempt`. Add a unit test: construct a scorer with a fake `MasteryGraphService`, call `scoreQuestions`, have the fake return updated mastery, call `scoreQuestions` again, and assert the new mastery values are used.
