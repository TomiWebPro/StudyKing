# Systemic: NotificationService public methods return Future<void> instead of Result<T>

## Severity
Medium-High — 12+ public methods violate the Result<T> convention; callers cannot detect notification failures

## Affected area
- `lib/core/services/notification_service.dart` (lines 126–347)

## Description
The entire `NotificationService` class exposes **12+ public methods** that return `Future<void>` instead of `AGENTS.md-required` `Future<Result<void>>`. These include:

| Method | Line | Purpose |
|--------|------|---------|
| `showNotification` | 126 | Generic push notification |
| `showDailyReminder` | 159 | Scheduled daily reminder |
| `showRevisionNudge` | 207 | Study revision nudge |
| `showOverworkWarning` | 224 | Overwork warning |
| `showPlanAdjustmentSuggestion` | 240 | Plan adjustment prompt |
| `showLessonReminder` | 256 | Upcoming lesson reminder |
| `showLowMasteryWarning` | 275 | Low mastery alert |
| `showBadgeUnlocked` | 294 | Badge unlock celebration |
| `showLessonReady` | 311 | New lesson available |
| `showMentorMessage` | 328 | Mentor communication |
| `cancelNotification` | 343 | Cancel scheduled notification |
| `cancelAll` | 347 | Cancel all notifications |

None of these methods catch exceptions or wrap their return values in `Result<T>`. If any platform-specific notification call fails (e.g., Android permission revoked, iOS notification service down), the exception propagates uncaught through the stack trace, potentially crashing calling code. Callers have zero visibility into whether notifications were actually dispatched.

Compare with other services in the codebase that correctly wrap similar operations:
```dart
// ✅ Correct pattern from study_timer_service.dart:
Future<Result<int>> getDailyCapMinutes() async {
  try {
    return Result.success(SettingsService.getDailyCapMinutes());
  } catch (e) {
    _logger.w('Failed to get daily cap minutes', e);
    return Result.failure(e.toString());
  }
}
```

## Steps to reproduce
Not applicable — visible via source code inspection. To observe behavioral impact:
1. Revoke notification permissions at OS level while the app is running.
2. Trigger any notification method (e.g., wait for a scheduled reminder).
3. Observe: the exception crashes the calling code path; no Result wrapper exists to handle it gracefully.

## Expected vs Actual
| | Expected | Actual |
|---|---|---|
| Return type | `Future<Result<void>>` | `Future<void>` |
| Error detection | Caller checks `result.isFailure` / `.error` | No error detection possible; exceptions bubble up uncaught |

## Code analysis
- AGENTS.md line 62: "Public repository and service method return types must be `Result<T>`."
- 12 distinct public methods affected — this is not an edge case. The entire notification API surface is non-compliant.
- Each method calls `plugin.show()`, `plugin.periodicallyShow()`, or `plugin.cancelScheduledNotifications()` which can throw platform exceptions.
- There is exactly ONE internal `_createNotificationChannels` method (line 80+) that does NOT need Result<T> because it's private (starts with `_`).
- Other notification-related methods in the same class that ARE covered by Result<T>: `startListening()`, `stopListening()` — these show the pattern IS known, but the public trigger methods were overlooked.

Wait — let me recheck `stopListening`:
```dart
Future<void> stopListening() async {
```
Actually `stopListening` ALSO returns `Future<void>`. Let me check voice_service instead...

The `NotificationService.stopListening` equivalent doesn't exist here; that method lives in `voice_service.dart`. So NotificationService has 12 public methods all returning `Future<void>`.

## Suggested approach
Change each public method signature to `Future<Result<void>>`:
```dart
Future<Result<void>> showNotification({
  required int id,
  required String title,
  required String body,
  String? payload,
  String? channelId,
  String? channelName,
}) async {
  try {
    if (_l10n == null) return Result.failure('l10n not initialized');
    // ... notification details setup ...
    await plugin.show(id, title, body, details, payload: payload);
    return Result.success(null);
  } catch (e) {
    _logger.w('Failed to show notification $id', e);
    return Result.failure(e.toString());
  }
}
```

Apply the same pattern to all 12 methods. Update callers (e.g., `study_timer_service.dart` line 212 which calls `showNotification`) to check the Result before proceeding.
