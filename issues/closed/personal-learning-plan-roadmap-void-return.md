# PersonalLearningPlanService.linkDailyPlanToRoadmap returns Future<void> instead of Result<void>

## Severity
Medium — Violates AGENTS.md Result<T> convention. The method performs Hive persistence (roadmap milestone updates) but callers have no way to know if the operation succeeded or failed. Silent failures in plan adherence tracking could cause roadmap progress to stall without any visible indication.

## Affected area
- `lib/features/planner/services/personal_learning_plan_service.dart` lines 635–664

## Description
The public method `linkDailyPlanToRoadmap()` has return type `Future<void>` instead of the AGENTS.md-required `Future<Result<void>>`. This method:

1. Initializes `_roadmapRepository` via Hive box open (can throw)
2. Reads roadmaps from storage (can fail)
3. Updates and saves milestone completion status (can throw on write failure)

None of these operations are wrapped in a try/catch, so any exception propagates uncaught through the stack trace. Since the caller cannot inspect a Result, there is no graceful degradation path.

### How it's called

From `recordDailyAdherence()` at line 625:
```dart
await linkDailyPlanToRoadmap(studentId, completedTopicIds);
// No Result check; if this throws, the entire recordDailyAdherence flow may break
```

Compare with other public methods in the same service that correctly return `Result<T>`:
- `generatePlan(...)` → `Future<Result<PersonalLearningPlan>>` (line 84)
- `recordDailyAdherence(...)` → `Future<Result<void>>` (line 567)
- `redistributeMissedWorkloadForStudent(...)` → `Future<Result<void>>` (line 666)
- `extendPlan(...)` → `Future<Result<void>>` (line 753)

## Steps to reproduce
Not applicable — visible via source code inspection. Behavioral impact manifests when:

1. Hive box for roadmaps is corrupt or cannot be opened
2. A daily adherence record triggers `recordDailyAdherence()` which calls `linkDailyPlanToRoadmap()`
3. `init()` on line 639 throws because the roadmap box is unavailable
4. Exception bubbles up — since the caller (`recordDailyAdherence` at line 625) does not catch it, the entire adherence recording flow aborts
5. User sees no plan adherence recorded for the day, and roadmap milestones never update

## Expected vs Actual

| | Expected | Actual |
|---|---|---|
| Return type | `Future<Result<void>>` | `Future<void>` |
| Error propagation | Caller can check `result.isFailure`, log contextually, and degrade gracefully | Exceptions bubble uncaught; entire calling flow may abort |
| Method safety | Wrapped in try/catch with `_logger.w(...)` before returning `Result.failure` | No try/catch at all — raw platform/repository exceptions propagate |

## Code analysis
- **AGENTS.md line 62**: "Public repository and service method return types must be `Result<T>`."
- This is the only public method in `PersonalLearningPlanService` (lines 46–1112) that does I/O yet does not return `Result<T>`.
- The method interacts with `_roadmapRepository` which opens a Hive box and writes to it — both are I/O operations that can legitimately fail (corrupted storage, permission errors, insufficient disk space).
- Other methods in this service that interact with repositories (`getBySubject`, `loadPlan`, `savePlan`) all use `Result<T>` properly.
- Existing closed issue `scanner-public-methods-return-raw-types.md` covered many services' raw return types including `ExamSessionService.startExam/cancelExam`, but did NOT list this specific method because the scanner focused on different files.

## Suggested approach
Change the signature and wrap internal operations in try/catch:

```dart
Future<Result<void>> linkDailyPlanToRoadmap(
  String studentId,
  List<String> completedTopicIds,
) async {
  try {
    await _roadmapRepository.init();
    final roadmapsResult = await _roadmapRepository.getRoadmapsByStudent(studentId);
    final roadmaps = roadmapsResult.data ?? [];
    for (final roadmap in roadmaps) {
      // ... existing logic unchanged ...
    }
    return Result.success(null);
  } catch (e) {
    _logger.w('Failed to link daily plan milestones to roadmaps', e);
    return Result.failure('linkDailyPlanToRoadmap: $e');
  }
}
```

Update the call site in `recordDailyAdherence()` at line 625:
```dart
final roadmapResult = await linkDailyPlanToRoadmap(studentId, completedTopicIds);
if (roadmapResult.isFailure) {
  _logger.w('Failed to update roadmap milestones during adherence record: ${roadmapResult.error}');
}
```

Run `flutter analyze` after changes. If tests exist for `PersonalLearningPlanService`, they should still pass since the change is additive (the successful path behavior is identical; error handling is now surfaced).
