# InstrumentationService: public methods return raw types instead of Result<T>

## Severity
Medium — Convention violation combined with silent error swallowing

## Affected area
- `lib/core/services/instrumentation_service.dart` lines 99–125 (`recordPlanAdherence`)
- `lib/core/services/instrumentation_service.dart` lines 202–210 (`getAdherenceHistory`)
- `lib/core/services/instrumentation_service.dart` lines 212–214 (`getImprovementHistory`)

## Description
Three public methods on `InstrumentationService` do not follow the AGENTS.md convention that "Public repository and service method return types must be `Result<T>`."

### Method 1: `recordPlanAdherence` (lines 99–125)
```dart
void recordPlanAdherence({required String studentId, ...}) {
  ...
  _adherenceRepository?.create(model);
}
```
Returns `void`. If `_adherenceRepository.create()` throws an exception, it propagates uncaught as an unhandled async exception through the stack trace. There is no try-catch block, no Result<T> wrapper, and no way for callers to detect failure.

### Method 2: `getAdherenceHistory` (lines 202–210)
```dart
Future<List<PlanAdherenceModel>> getAdherenceHistory(String studentId) async {
  if (_adherenceRepository == null) return [];
  final result = await _adherenceRepository.getByStudent(studentId);
  if (result.isFailure) {
    _logger.w('getAdherenceHistory failed for $studentId: ${result.error}');
    return [];
  }
  return result.data ?? [];
}
```
Returns unwrapped `Future<List<PlanAdherenceModel>>`. On repo failure it returns `[]` silently — the caller has no way to distinguish between "no adherence records exist" and "the repository call failed." This is data loss by silent failure.

### Method 3: `getImprovementHistory` (lines 212–214)
```dart
List<MasteryImprovementMetric> getImprovementHistory(String studentId) {
  return _improvementTracker.getImprovements(studentId);
}
```
Returns raw list type. No Result wrapping. While this method currently accesses in-memory state and may never fail, it violates the convention and provides no future-proofing for when the storage backing changes.

Note: Other methods in this same class DO correctly return Result<T>:
- `trackMasteryImprovement()` → `Future<Result<void>>` ✅
- `getInstrumentationDashboard()` → `Future<Result<Map<String, dynamic>>>` ✅
- `exportInstrumentationData()` → `Future<Result<void>>` ✅

This inconsistency confirms that `recordPlanAdherence`, `getAdherenceHistory`, and `getImprovementHistory` were overlooked.

## Steps to reproduce
Not applicable — visible via source code inspection. To observe the behavioral impact:
1. Call `recordPlanAdherence()` after the adherence repository fails initialization. The call succeeds silently with no feedback.
2. Call `getAdherenceHistory()` after the adherence repository enters a failed state. An empty list is returned but the caller cannot tell if the repository failed or there are simply no records.

## Expected vs Actual
| | Expected | Actual |
|---|---|---|
| Return type of public service methods | `Result<T>` / `Future<Result<T>>` | `void`, `Future<List<T>>`, `List<T>` |
| Error propagation | Caller can inspect success/failure via Result | Failures silently swallowed; exceptions bubble up uncaught |

## Code analysis
- AGENTS.md line 62: "Public repository and service method return types must be `Result<T>`."
- `recordPlanAdherence` (line 99): The only potential exception point is `_adherenceRepository?.create(model)` (line 124), which could fail if the Hive box isn't open or write permissions change. Without Result<T>, callers have zero visibility into this.
- `getAdherenceHistory` (line 202): Returns empty list on failure. Consumers like dashboard widgets will show "no data" even when the real issue is a repo error — making debugging harder.
- `getImprovementHistory` (line 212): Currently safe (in-memory operation) but still violates convention for uniformity.

## Suggested approach
1. Change `recordPlanAdherence` to return `Result<void>` and wrap the create call in try-catch:
   ```dart
   Future<Result<void>> recordPlanAdherence({...}) async {
     if (_adherenceRepository == null) return Result.failure('AdherenceRepository not available');
     try {
       await _adherenceRepository.create(model);
       return Result.success(null);
     } catch (e) {
       _logger.w('Failed to record plan adherence', e);
       return Result.failure(e.toString());
     }
   }
   ```
2. Change `getAdherenceHistory` to return `Future<Result<List<PlanAdherenceModel>>>` and properly propagate failures rather than returning empty lists.
3. Change `getImprovementHistory` to return `Result<List<MasteryImprovementMetric>>` for convention compliance.
