# Weak areas sheet shows "No weak areas found" success state when loading fails

Status: claimed by codex-study at 2026-12-12T10:38:18Z
Shard: system
Screenshots:
- build/screenshots/20261212-090956-93049a1c/overlay_weakEmpty_en_375_light.png (375px phone)
- build/screenshots/20261212-090956-93049a1c/overlay_weakEmpty_es_375_light.png (375px phone, es)
- build/screenshots/20261212-090956-93049a1c/overlay_weakEmpty_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (_weakTopicsProvider ~17-24, error branch ~47-51, _buildEmptyState ~85-107)

## Current
Both failure paths of the weak-areas sheet render the positive empty state: a primary-coloured `Icons.check_circle` with "No weak areas found". `_weakTopicsProvider` converts a failed `getWeakTopics` result into an empty list (`if (result.isFailure) return <MasteryState>[];`, line 22, no log), and the provider `error:` branch maps to `_buildEmptyState` (line 49). A student whose mastery service is failing is told everything is fine, and the failure is swallowed silently, which violates the AGENTS.md rule that every caught error is logged.

## Proposed
Widget/service-level fix:
- Log the failure with a class-level `static final Logger` at `.w()` level in the provider.
- Do not collapse failure into `[]`; surface a localized error state with a Retry action that calls `ref.invalidate(_weakTopicsProvider(studentId))` (and reserve `_buildEmptyState` for `result.data!.isEmpty`).
- Add the new strings to both ARB files (`noWeakAreasFound` stays for the true-empty case).
- Extend the golden test with a failing-service override so the error state is covered.

## Acceptance
- [ ] Phone 375px: with a failing mastery service the sheet shows a localized error message + Retry (en and es), no checkmark; at 2.0 text scale nothing overflows.
- [ ] Desktop 1200px+: same behaviour with the sheet's max-width respected.
- [ ] With an empty-but-successful result the checkmark state still renders "No weak areas found".
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules, error logging)
