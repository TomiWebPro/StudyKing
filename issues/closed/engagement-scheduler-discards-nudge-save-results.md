# EngagementScheduler discards nudge/session persistence Results — failed writes masked, duplicate notifications
Status: claimed by ling-fixer at 2026-10-11T14:58:29Z

## Severity
Medium — failed Hive writes are silently dropped while notifications still fire for nudges that were never persisted, and the same nudge is re-created and re-notified on the next daily run (no record it was ever sent).

## Affected area
Core services — `lib/core/services/engagement_scheduler.dart` (`_backfillMissedChecks`, `_sendOverworkNudges`, `_sendRevisionNudges`, `_sendPlanAdjustmentNudges`, `_sendAdherenceNudges`, `_autoFinalizeStaleSessions`)

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* and the closed `services-mask-failed-result-as-success.md` / open `flashcard-review-service-discards-save-failure.md` / open `badge-repository-create-discards-save-result.md` issues establish that discarding a repository write `Result` masks failures. `EngagementScheduler` does this at six sites. `EngagementNudgeRepository.create` → `Repository.put` catches every exception and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`) — so the discarded failures are unrecoverable:

```dart
await _nudgeRepository.create(nudge);          // Result discarded
final notifResult = await _notificationService.showOverworkWarning(...);  // fires anyway
```

Sites:
- `_backfillMissedChecks` (line 139) — welcome-back nudge.
- `_sendOverworkNudges` (line 277) — overwork nudge, then `showOverworkWarning`.
- `_sendRevisionNudges` (line 300) — revision nudge, then `showRevisionNudge`.
- `_sendPlanAdjustmentNudges` (line 327) — plan-adjustment nudge, then `showPlanAdjustmentSuggestion`.
- `_sendAdherenceNudges` (line 369) — auto-regeneration nudge.
- `_autoFinalizeStaleSessions` (line 402) — `await _sessionRepository!.save(finalized.id, finalized)` discarded.

Because nudge generation is stateless (recomputed from current stats on every run), a nudge whose `create` failed is re-created and re-notified on the next daily check (`_runDailyChecks`) — duplicate notifications. It also breaks `getTodayCount`-based throttling (the failed nudge is never counted) and the nudge history (`getNudgeHistory` → `getByStudent`), which will not contain the nudge the user was shown. For `_autoFinalizeStaleSessions`, a failed save leaves the stale session with `endTime == null && !completed`, so it still counts as an *active* session (`SessionRepository.getActive`, `getTodayStats`) and is re-processed on every `init()`.

## Steps to reproduce
1. Make the `engagement_nudges` Hive box unwritable (box not open / disk full) so `Repository.put` returns `Result.failure`.
2. Trigger the daily check (`_runDailyChecks`, or Settings → "Run daily checks now" → `runDailyChecksNow`).
3. Observe: the overwork/revision/plan-adjustment notification is shown even though no `EngagementNudgeModel` row was written; the next daily run shows it again.
4. For stale sessions: with the sessions box failing, `_autoFinalizeStaleSessions` logs "Auto-finalized stale session" but the session remains active.

**Expected vs Actual**

- **Expected:** each `create`/`save` `Result` is checked; on failure the failure is logged with `_logger.w`, the notification is skipped (or at least the failure is surfaced), and stale-session finalization is retried/flagged.
- **Actual:** write failures are silently dropped; notifications fire for unpersisted nudges and recur daily; failed-to-finalize sessions remain "active".

## Code analysis
- `lib/core/services/engagement_scheduler.dart:139` — `_backfillMissedChecks`: `await _nudgeRepository.create(EngagementNudgeModel(...))` discarded.
- `lib/core/services/engagement_scheduler.dart:277` — `_sendOverworkNudges`: `await _nudgeRepository.create(nudge)` discarded, then `showOverworkWarning` (`:278-284`).
- `lib/core/services/engagement_scheduler.dart:300` — `_sendRevisionNudges`: same pattern, then `showRevisionNudge` (`:303-310`).
- `lib/core/services/engagement_scheduler.dart:327` — `_sendPlanAdjustmentNudges`: same pattern, then `showPlanAdjustmentSuggestion` (`:329-335`).
- `lib/core/services/engagement_scheduler.dart:369` — `_sendAdherenceNudges`: `create` discarded.
- `lib/core/services/engagement_scheduler.dart:402` — `_autoFinalizeStaleSessions`: `await _sessionRepository!.save(finalized.id, finalized)` discarded; log at `:403` claims success unconditionally.
- `lib/core/data/repository.dart:67-75` — `put` never throws; returns `Result.failure` on error (the reason the surrounding `try/catch` at `:286-288` etc. cannot catch these failures).
- `lib/core/data/repositories/engagement_nudge_repository.dart:16-18` — `create` returns `Future<Result<void>>`.
- Precedent issues for this exact defect class: `issues/open/flashcard-review-service-discards-save-failure.md`, `issues/open/badge-repository-create-discards-save-result.md`, `issues/closed/services-mask-failed-result-as-success.md` (none of which cover `engagement_scheduler.dart`).

## Suggested approach
Branch on each write result, e.g.:

```dart
final createResult = await _nudgeRepository.create(nudge);
if (createResult.isFailure) {
  _logger.w('Failed to persist ${nudge.nudgeType} nudge', createResult.error);
  continue; // or: skip the notification for this nudge
}
```

For `_autoFinalizeStaleSessions`, check the `save` result and only log "Auto-finalized" on success (log a `.w` on failure). Add a unit test with a fake `EngagementNudgeRepository` whose `create` returns `Result.failure`, asserting `_sendOverworkNudges`/`_sendRevisionNudges` do not call `showOverworkWarning`/`showRevisionNudge` (or that the failure is logged) and that `runDailyChecksNow` still returns success.
