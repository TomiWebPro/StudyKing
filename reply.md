## Resolver attempt 1 6989a0a5

Merged `origin/master` into the head branch (merge commit `fbfc260a`) and pushed `6989a0a5`.

### Merger NO-GO / Codecov `Tests Failed` (bbe34c70)

- Failing: `ReadinessScorer - _ensureDataLoaded with services loads data from mastery service when no maps provided` (Expected 'q1', Actual 'q2'). Reproduced locally at `bbe34c70`.
- Root cause: the test fixture wrote `lastAttempt: DateTime.now()` with a persisted `reviewUrgency: 0.9` and expected the persisted urgency to rank q1 first. #1351's accepted behavior is explicitly the opposite: "Urgency increases with time since the last attempt, independent of when the state was written" (`MasteryState.reviewUrgencyAt(now)` derives urgency from `lastAttempt`; a topic attempted just now has urgency 0.1, not 0.9). The scorer behavior is correct, so the expectation was wrong: I fixed the test, not `ReadinessScorer` (say-so per the resolver brief).
- Fix: the fixture now reads a state 10 days after it was written (`lastAttempt = now - 10d`) while the persisted `reviewUrgency` stays 0.1 (the value written right after the attempt), so the test proves read-time derivation wins over the stale persisted value. Added `expect(result.first.topicMastery, isNotNull)` so the test still proves `_ensureDataLoaded` loaded the service snapshot into the scorer.
- Local: `flutter test test/features/practice/services/additional_practice_service_coverage_test.dart` -> 36 passed.
- Codecov: the latest Codecov comment on this PR only reports `Tests Failed`; it carries no `Files with missing lines` table to address. Patch coverage was checked locally instead: `flutter test --coverage` over the affected test files shows no instrumented changed line uncovered in any of the PR-changed lib files (`mastery_state_model.dart`, `mastery_calculation_service.dart`, `exam_session_screen.dart`, `exam_session_service.dart`, `readiness_scorer.dart`, `teaching_providers.dart`, `feedback_analyzer.dart`).

### Architect marker `failure-as-empty @ bbe34c70`

- Point 1 ("a one-sided read failure must also return `Result.failure` (aggregate only when BOTH reads succeeded)"): done in `lib/features/teaching/services/feedback_analyzer.dart` - `analyzeStudent` now collects every failed read (`feedback: <err>; reported feedback: <err>`) and returns `Result.failure` unless both reads succeeded. The both-failed and `catch -> Result.failure` improvements are kept.
- Point 2 ("drop the `?? const []` masking"): removed; after the success check the payloads are read directly instead of being defaulted to empty lists.
- Point 3 ("no defaultable bool"): removed `FeedbackAnalysis.isPartial`, which had no production consumer.
- Tests updated/added in `test/features/teaching/services/feedback_analyzer_test.dart`: one-sided failure of the reported read (`:108`), one-sided failure of the student read (`:117`), throwing read (`:127`), full analysis when both succeed (`:136`). No assertion was weakened.

### Other

- `flutter analyze` clean on the three touched files; relevant unit/widget test files pass locally.
- Not addressed in this attempt: the older architect marker `provider-capability-per-site @ bbe34c70`, which asks for a cross-cutting `LlmProvider.requiresApiKey` refactor across ~8 call sites plus behavior changes at the Quick Guide gates. It is outside this resolver lane's assigned scope and would need its own change and tests.
