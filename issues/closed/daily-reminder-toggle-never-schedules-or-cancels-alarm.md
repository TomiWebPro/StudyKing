# Daily-reminder toggle is not wired to the notification scheduler — enabling never schedules, disabling never cancels

**Severity:** Medium — the "Daily reminders" feature is silently non-functional in both directions: turning it on does not register any alarm, and turning it off leaves a previously registered alarm firing forever.

**Affected area:** Settings — `lib/features/settings/presentation/settings_screen.dart` (daily-reminder `SwitchListTile` `:263-270`, `_showDailyReminderTimePicker` `:800-827`); `lib/core/services/notification_service.dart` (`showDailyReminder` `:189`, `cancelNotification` `:449` — zero call sites in `lib/`); `lib/core/providers/shared_providers.dart` (`SettingsController.updateSettings` `:95-112`).

## Description

The `dailyReminderEnabled` switch is connected only to `SettingsRepository.updateSettings`, which persists the flag into the Hive settings box. Nothing else in `lib/` reacts to it:

- `showDailyReminder` has exactly **one** call site — the "Reminder time" tile's time picker (`settings_screen.dart:812`, notification id `9999`).
- `cancelNotification`/`cancelAll` (`notification_service.dart:449-467`) are **never called anywhere in `lib/`** (grep-verified: only the definitions match).

Two concrete defects follow:

1. **Enable schedules nothing.** Flipping the toggle ON registers no alarm. The persisted `dailyReminderHour`/`dailyReminderMinute` (defaults `9`/`0`, `settings_box.dart:129-132`) are displayed in the "Reminder time" tile (`settings_screen.dart:272-279`) but are never used for scheduling — the reminder never fires unless the user additionally opens the tile and confirms the picker.
2. **Disable cancels nothing.** Flipping the toggle OFF does not cancel the already-registered `zonedSchedule` alarm (id `9999`, `matchDateTimeComponents: DateTimeComponents.time`), so the daily reminder keeps firing every day after the user has disabled the feature.

Contrast with the sibling toggles: `revisionRemindersEnabled`, `lessonNotificationsEnabled`, `overworkAlertsEnabled`, `planAdjustmentNotificationsEnabled` are all honored through `EngagementScheduler._isNotificationEnabled` gates (`engagement_scheduler.dart:358-372`). The daily reminder is the only notification type whose toggle is disconnected from scheduling.

## Steps to reproduce

1. Settings → Notifications → enable "Daily reminders" (do not touch "Reminder time").
   - **Expected:** a daily notification at the persisted time (default 9:00 AM).
   - **Actual:** nothing is scheduled — `showDailyReminder` is never invoked.
2. Open "Reminder time", pick a time and confirm → the alarm is registered (id `9999`).
3. Disable "Daily reminders".
   - **Expected:** no more daily reminders.
   - **Actual:** the `zonedSchedule` alarm remains registered with the OS and keeps firing daily; `cancelNotification(9999)` is never called.

## Code analysis

- `lib/features/settings/presentation/settings_screen.dart:263-270` — toggle `onChanged` only calls `updateSettings(SettingsUpdate(dailyReminderEnabled: value))`.
- `lib/features/settings/presentation/settings_screen.dart:800-827` — `_showDailyReminderTimePicker` is the sole `showDailyReminder` caller (magic id `9999` at `:813`).
- `lib/core/providers/shared_providers.dart:95-112` — `SettingsController.updateSettings` only persists settings and reloads state; no notification wiring.
- `lib/core/services/notification_service.dart:449-457` — `cancelNotification` exists but has no call sites in `lib/`.
- `lib/core/services/engagement_scheduler.dart` — `init()`/`_runDailyChecks`/`_scheduleDailyCheck` never schedule or cancel the daily reminder.
- `lib/features/settings/data/models/settings_box.dart:129-132` — defaults: `dailyReminderHour = 9`, `dailyReminderMinute = 0`, `dailyReminderEnabled = false`.

## Suggested approach

1. When the toggle flips ON (or at startup when `dailyReminderEnabled` is already true, e.g. in `EngagementScheduler.init()`), schedule the daily reminder at the persisted `dailyReminderHour`/`dailyReminderMinute` via `showDailyReminder`.
2. When the toggle flips OFF, call `cancelNotification(<daily-reminder-id>)`; extract the magic `9999` into a shared constant (e.g. `NotificationIds.dailyReminder`) so schedule and cancel agree.
3. Gate `_showDailyReminderTimePicker`'s scheduling on `settings.dailyReminderEnabled` so scheduling can't happen while disabled.
4. Tests: widget/unit test that enabling the toggle triggers `zonedSchedule` with the persisted time, and disabling triggers `cancel` with the same id (mock the notifications method channel as in `test/core/services/notification_service_test.dart`).
