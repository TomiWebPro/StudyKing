# MentorWellbeingService discards nudge create Results — failed writes masked, cap accounting broken
Status: claimed by opencode-builder at 2026-10-12T02:25:43Z

## Severity
Low-Medium — a failed `EngagementNudgeModel` write is silently dropped while the nudge message is still returned to the user, and the unpersisted nudge is never counted by `getTodayCount`, so the per-day cap (itself tracked in `mentor-wellbeing-nudge-cap-never-applies-by-default.md`) cannot account for it.

## Affected area
Mentor — `lib/features/mentor/services/mentor_wellbeing_service.dart` (`_checkOverwork`, `_checkLateNight`, `_checkRevisionNeeded`, `_checkStreak`)

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* `MentorWellbeingService` persists each generated wellbeing nudge with `_nudgeRepo.create(...)` and discards the returned `Future<Result<void>>` at five sites. `EngagementNudgeRepository.create` → `Repository.put` catches every exception and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`) — so write failures are unrecoverable and invisible:

```dart
await _nudgeRepo.create(EngagementNudgeModel(...));  // Result discarded
messages.add(msg);                                    // nudge shown to the user anyway
```

Sites: `_checkOverwork` (line 57), `_checkLateNight` (line 73), `_checkRevisionNeeded` (line 89), `_checkStreak` streak branch (line 103), `_checkStreak` inactivity branch (line 145).

Impact:
- `checkWellbeingAndGenerateNudges()` returns the message regardless of persistence, so the mentor chat appends a nudge (`mentor_screen.dart:448`) and `EngagementScheduler._sendMentorNudges` shows a notification for a nudge that was never stored.
- `getTodayCount` (used by the `_maxNudgesPerDay` throttle at `:42-44`) only counts persisted rows, so failed writes are invisible to the cap — the same nudge is regenerated and re-shown on the next chat message / scheduler run.
- The nudge history (`getRecentByStudent`) never contains the nudge the user was shown.

This is the same defect class as the open `flashcard-review-service-discards-save-failure.md` and `badge-repository-create-discards-save-result.md` issues; neither covers `mentor_wellbeing_service.dart`. The open `mentor-wellbeing-nudge-cap-never-applies-by-default.md` covers the cap's `dailyCap > 0` gating only, not the discarded create results.

## Steps to reproduce
1. Make the `engagement_nudges` Hive box unwritable (box not open / disk full) so `Repository.put` returns `Result.failure`.
2. Ensure a wellbeing condition holds (late-night session today, ≥3 at-risk questions, or ≥7-day streak / ≥48 h inactivity).
3. Open the Mentor and send a chat message (or wait for the scheduler's `_sendMentorNudges`).
4. Observe: the nudge message appears in chat even though no `EngagementNudgeModel` row was written; sending another message produces the same nudge again (it is never counted against the daily cap).

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the failure is logged with `_logger.w` and the nudge is excluded from `messages` (or otherwise not reported as a persisted nudge).
- **Actual:** write failures are silently dropped; unpersisted nudges are shown and re-shown because the cap counter never sees them.

## Code analysis
- `lib/features/mentor/services/mentor_wellbeing_service.dart:57-63` — `_checkOverwork`: `await _nudgeRepo.create(...)` discarded, then `messages.add(msg)`.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:73-79` — `_checkLateNight`: same pattern.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:89-95` — `_checkRevisionNeeded`: same pattern.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:103-109` — `_checkStreak` (≥7-day streak): same pattern.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:145-151` — `_checkStreak` (inactivity): same pattern.
- `lib/core/data/repository.dart:67-75` — `put` never throws; returns `Result.failure` on error (so the `Result.capture` wrapper at `:33` cannot observe these failures).
- `lib/core/data/repositories/engagement_nudge_repository.dart:16-18` — `create` returns `Future<Result<void>>`.
- Consumers: `lib/features/mentor/presentation/mentor_screen.dart:448` (appends returned messages to chat), `lib/core/services/engagement_scheduler.dart:180` (`_sendMentorNudges`).

## Suggested approach
Branch on each create result:

```dart
final createResult = await _nudgeRepo.create(EngagementNudgeModel(...));
if (createResult.isFailure) {
  _logger.w('Failed to persist ${nudgeType} wellbeing nudge', createResult.error);
  return; // do not add the message for the unpersisted nudge
}
messages.add(msg);
```

Add a unit test with a fake `EngagementNudgeRepository` whose `create` returns `Result.failure`, asserting `checkWellbeingAndGenerateNudges` does not include the nudge in the returned messages and logs the failure.
