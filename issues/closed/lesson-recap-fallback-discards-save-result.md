# LessonRecapService.generateAndStoreRecap fallback path discards saveRecap Result — failed fallback persist masked as success

Status: claimed by issue-fixer-tomi at 2026-10-14T03:35:21Z
**Severity:** medium — when the LLM recap call throws a transport
error AND the fallback write fails, the method reports success
while the recap is never persisted; callers (and tests) treat the
recap as stored.
**Affected area:** Teaching —
`lib/features/teaching/services/lesson_recap_service.dart`
(`generateAndStoreRecap`, catch/fallback path, line 200)
**Reported by:** inline finder pass (sk-finder rules)

## Description

AGENTS.md: *"Public repository and service method return types
must be `Result<T>`"* and failures must propagate. The **main**
path of `generateAndStoreRecap` correctly checks the save result
(`lesson_recap_service.dart:190-193`):

```dart
final saveResult = await _repository.saveRecap(recap);
if (saveResult.isFailure) {
  return Result.failure(saveResult.error);
}
return Result.success(recap);
```

But the **catch** path — entered when the LLM call throws a
transport error — discards the `saveRecap` result and returns
success unconditionally:

```dart
} catch (e) {
  _logger.w('Unexpected error generating lesson recap', e);
  try {
    final fallback = _deriveFallbackRecap(
        session: session, messages: messages, id: id);
    await _repository.saveRecap(fallback);   // line 200 — Future<Result<void>> discarded
    return Result.success(fallback);           // line 201 — unconditional
  } catch (storeErr, stackTrace) {             // line 202 — unreachable for Hive failures
    _logger.w('Failed to generate and store lesson recap', storeErr, stackTrace);
    return Result.failure('Failed to generate lesson recap: $storeErr');
  }
}
```

`LessonRecapRepository.saveRecap` → `create` → `Repository.put`
(`lib/core/data/repository.dart`) catches every exception internally
and returns `Result.failure` — it never throws. Therefore the inner
`catch (storeErr)` at line 202 is unreachable for the realistic
failure mode (box not open / disk full / corrupted box): a failed
fallback write returns `Result.failure`, the `await` completes
normally, and `generateAndStoreRecap` returns
`Result.success(fallback)` even though the recap was never stored.

## Steps to reproduce

1. Make the `lessonRecaps` Hive box unwritable (box not open,
   disk full).
2. Trigger a lesson recap whose LLM call throws a transport error
   (so the catch path runs and the fallback recap is derived).
3. Observe: `generateAndStoreRecap` returns `Result.success`,
   but `LessonRecapRepository.getBySession` finds nothing — the
   recap was never persisted.

**Expected vs Actual**

- **Expected:** the fallback `saveRecap` result is checked; on
  failure the method returns `Result.failure(saveResult.error)`.
- **Actual:** a failed fallback write is indistinguishable from
  success.

## Code analysis

- `lib/features/teaching/services/lesson_recap_service.dart:200`
  — `await _repository.saveRecap(fallback);` result discarded.
- `lib/features/teaching/services/lesson_recap_service.dart:201`
  — unconditional `return Result.success(fallback);`.
- `lib/features/teaching/services/lesson_recap_service.dart:202-205`
  — inner `catch` only fires for thrown exceptions, which
  `saveRecap` never throws for Hive errors.
- `lib/features/teaching/services/lesson_recap_service.dart:190-193`
  — the main path already branches on the save result; the catch
  path is the gap.
- `lib/features/teaching/data/repositories/lesson_recap_repository.dart:17-19`
  — `saveRecap` → `create` → `super.put`, returns
  `Future<Result<void>>`.

## Suggested approach

Mirror the main path in the catch block:

```dart
final fallback = _deriveFallbackRecap(session: session, messages: messages, id: id);
final saveResult = await _repository.saveRecap(fallback);
if (saveResult.isFailure) {
  return Result.failure(saveResult.error);
}
return Result.success(fallback);
```

Add a regression test: a fake repository whose `saveRecap` returns
`Result.failure`, with the LLM set to throw, must yield
`generateAndStoreRecap` returning `Result.failure` (not success)
and no persisted recap.
