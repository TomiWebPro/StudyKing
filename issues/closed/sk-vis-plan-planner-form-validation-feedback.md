# Planner form gives no inline feedback: Days/Hours are bare fields and Generate Plan stays fully enabled when they are empty

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (Days/Hours `TextField`s ~lines 433-487; Plan name field ~lines 491-498; Generate Plan `FilledButton.icon` ~lines 500-512; `_generatePlan` validation ~lines 184-197)
- lib/l10n/app_en.arb / lib/l10n/app_es.arb (`days`, `hoursPerDay`, `planName`, `fillAllFieldsCorrectly`)

## Current
In every planner render the Days and Hours/Day inputs are empty outlined boxes with only a floating label, and the primary "Generate Plan" button is shown in its active filled style. There is no helper text, unit hint or error text anywhere in the form: tapping the button with empty/invalid values only shows a transient SnackBar (`fillAllFieldsCorrectly`), so nothing on screen marks which field is wrong or that the fields are required at all. The same is true at 375px and 1200px, in `en` and `es`.

## Proposed
Widget-level change in `study_plan_tab.dart` (no layout change):

- Add `helperText` to the Days and Hours/Day fields with the expected unit/range (en: "e.g. 30", "hours per day"; es: "p. ej., 30", "horas por día"). Reuse existing keys where possible, otherwise add two keys to both ARB files and run `flutter gen-l10n`.
- Track a per-field error state: on Generate Plan tap with `int.tryParse(...) == null` or a value <= 0, set `errorText` on the offending field(s) instead of relying on the SnackBar alone (the SnackBar can stay as a summary). Clear each `errorText` as soon as the user types a valid value, and also clear it on subject change.
- Keep the button enabled (Material pattern: enabled CTA, errors surfaced on tap) and keep `state.isGenerating` disabling it as today. Do not change the Days/Hours Row/Column breakpoint or the form width.

## Acceptance
- [ ] Phone 375px: with Days/Hours empty, tapping Generate Plan shows inline `errorText` under both fields in `en` and `es`; typing a valid number clears that field's error without a rebuild losing the other field's text
- [ ] Desktop 1200px+: unit hints are visible under both fields before any interaction; same inline error behaviour; no overflow at text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules; any new string added to both `app_en.arb` and `app_es.arb`)
