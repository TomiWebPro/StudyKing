# The same error surface speaks in four different voices and can leak raw exception text

Status: claimed by codex-study at 2026-12-12T10:39:11Z
Shard: system
Screenshots:
- build/screenshots/20261212-104231-c844b673/dashboard_error_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/lessons_error_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/mentor_error_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/planner_error_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/practice_error_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/tutor_error_en_375_light.png (375px phone)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, ~lines 34-68)
- lib/features/dashboard/presentation/dashboard_screen.dart (~lines 237-259)
- lib/features/lessons/presentation/lesson_list_screen.dart (~lines 142-143)
- lib/features/mentor/presentation/mentor_screen.dart (~lines 903-917)
- lib/features/teaching/presentation/tutor_screen.dart (_buildInitErrorCard ~lines 1192-1246)
- lib/l10n/app_en.arb (`somethingWentWrong`, `errorOccurred`, `lessonsLoadFailed`, `mentorInitFailed`)

## Current
The same centered error region carries unrelated messages across screens: "An error occurred.
Please try again." (dashboard/planner/practice/tutor goldens), "Could not load lessons.", and a
mentor message that names Settings as remediation. Two generic strings coexist even within one
surface: the shared widget's heading is "Something went wrong" while its body can be "An error
occurred. Please try again." Only the mentor message says which feature failed; the others never
do. The mentor path also interpolates a raw exception into `mentorInitFailed: {error}`, and the
tutor uses a bespoke `errorContainer` Card (horizontal Settings/Retry row) instead of the shared
`ErrorRetryWidget`, so the same failure has three different anatomies (bare column, colored card,
column with secondary action above primary). The heading-hierarchy gap itself is already tracked
separately in sk-vis-widgets-error-state-missing-heading; this issue is about copy and surface
divergence.

## Proposed
System-level error contract: one localized title naming the feature that failed, one optional
detail line, and a single shared fallback string; never render raw exception text (log it
instead). Extract one `ErrorState` surface (one container style, one icon token, defined action
order, `Wrap` for two actions) and use it for dashboard, lessons, planner, practice, tutor and
mentor.

## Acceptance
- [ ] Phone 375px: all six screens use the same error anatomy and one consistent message pattern (feature-specific title, no raw exception text)
- [ ] Desktop 1200px+: same anatomy stays centered and bounded at 520 max width
- [ ] `en` and `es` error strings both fit without truncation at 375px
- [ ] Two-action error states (Settings + Retry) keep a single button order across screens and do not overflow at 2x text scale
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (logged errors, Result<T>, l10n rules)
