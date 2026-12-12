# Semantic status colors use divergent scales and paint ordinary progress as error

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone)
Source:
- lib/core/theme/app_theme.dart (progressColor ~lines 335-340; urgencyColor ~lines 342-347; masteryColor ~lines 349-354; priorityColor ~lines 356-361)
- lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (mastery bar + accuracy mini-stat, ~lines 187-211 and ~line 283)
- lib/features/dashboard/presentation/widgets/summary_row.dart (metric accent and value color, ~lines 49-52)
- lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart (bar and label color, ~lines 82-96)
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (tint, fill and bar, ~lines 54, 81-107)
- lib/features/focus_mode/presentation/widgets/focus_timer_widget.dart (ring color, ~line 94)
- lib/features/dashboard/presentation/screens/topic_detail_screen.dart (accuracy color, ~lines 204 and 305)

## Current
Four helpers map a normalized value to a status color, each with its own scale:
- `progressColor`: `>= 0.8` primary, `>= 0.6` tertiary, else **error**.
- `masteryColor`: byte-for-byte the same implementation as `progressColor` (a duplicate, not a distinct semantic).
- `urgencyColor`: `> 0.7` error, `> 0.4` tertiary, else primary (strict `>`, different breakpoints, inverted meaning).
- `priorityColor`: `> 2.0` error, `> 1.0` tertiary, else primary (raw priority units, not normalized).

The same 0.4 value is therefore **error** in `progressColor` but **primary** in `urgencyColor`, and at exactly 0.6 or 0.8 progress flips color while urgency does not. `progressColor` is also used for ordinary completion: on the 375px dashboard golden the mastery bar is 8/20 = 40% and renders in the exact error red (`#B3261E` light, `#F2B8B5` dark) that the same screen uses for the weak-areas counter and that error surfaces use for failures. A learner at 40% mastery sees a failure color for a normal intermediate state, and the identical red appears for accuracy bars, syllabus completion, the planner overlay and the focus timer. Nothing documents which scale is authoritative, so any widget picking a helper gets different thresholds.

## Proposed
Define one documented semantic scale (e.g. a `StatusTone` enum: positive / neutral / warning / critical) as a ThemeExtension, and express progress, mastery, urgency and priority as mappings onto it with a single boundary convention (`>=`). Reserve `error` for genuine failure/error states; use the warning tone for "needs attention" progress and a neutral tone for normal low progress. Delete `masteryColor` (alias `progressColor`), and have widgets consume the tone rather than a raw `ColorScheme` role so the same metric reads the same on every screen. Contrast-check every tone against its background in light and dark.

## Acceptance
- [ ] Phone 375px: a 40% mastery bar is no longer the same red as an actual error; the weak-areas counter stays error.
- [ ] The four helpers share one boundary convention and documented breakpoints; the same normalized value maps to the same tone everywhere.
- [ ] Light and dark: each tone meets 3:1 contrast for graphical objects (WCAG 1.4.11) on its card/surface background.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
