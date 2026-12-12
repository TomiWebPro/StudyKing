# Text inputs mix outline, borderless-pill and filled surfaces with three focus rules

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone; plan form)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; chat composer)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone; chat composer)
Source:
- lib/core/theme/app_theme.dart (InputDecorationTheme: filled `surfaceContainerLowest`, 1px outline enabled border, 2px primary focus border, radius `sm`, ~lines 183-214)
- lib/core/widgets/conversation_input.dart (composer `TextField` decoration: borderless, fill `surfaceContainerHighest` at 0.8, 1.5px focus border, padding 20/12, ~lines 144-180)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (six fields with `border: const OutlineInputBorder()`, ~lines 418, 444, 455, 469, 480, 496)
- lib/features/practice/presentation/widgets/practice_session_question_card.dart (answer fields: `filled: true` + explicit `sm` radius, ~lines 44-51 and 65-72)
- lib/features/questions/presentation/widgets/question_card_widget.dart (answer fields: explicit outline + `surfaceContainerHighest` fill, ~lines 304-327)
- lib/features/planner/presentation/planner_screen.dart (three `OutlineInputBorder()` fields, ~lines 117, 127, 138)

## Current
The same "type here" control is drawn four different ways. The global theme gives every field a filled `surfaceContainerLowest` box with a 1px outline, a 2px focus ring and `AppRadius.sm` corners. `ConversationInput` (used by mentor and tutor) throws all of that away: no border at all, a `surfaceContainerHighest` fill at 0.8 alpha, a 1.5px focus ring, 20/12 content padding and a pill radius. Meanwhile 16 files (70 call sites) pass `border: OutlineInputBorder()` explicitly, which replaces the theme's border wholesale and falls back to Material's 4px default radius and default outline colour; `question_card_widget` adds a third fill (`surfaceContainerHighest`), and `practice_session_question_card` sets `filled: true` with only a radius override. In dark mode the theme's `surfaceContainerLowest` fill is *darker* than the scaffold, so filled fields read as inset holes, while in light mode the same fill is lighter than the surface and reads as raised. On `planner_screen_en_375_light` this shows as boxed outline fields next to each other with mismatched corners; on `mentor_screen_en_375_light` and `tutor_screen_en_375_light` the composer is a borderless grey pill. Corner-radius disagreements are already tracked in `sk-vis-widgets-corner-radius-tokens-unused`; this issue is the surface, border, focus and padding treatment.

## Proposed
Widget-level, one input contract in `AppTheme`:
1. Keep a single `InputDecorationTheme` as the source of truth (radius `sm`, enabled 1px `outline`, focus 2px `primary`, one content padding, one fill role that is *above* the surface in both brightnesses - e.g. `surfaceContainerHigh` rather than `surfaceContainerLowest`).
2. Remove the explicit `border: OutlineInputBorder()` overrides in those 16 files so fields inherit the theme instead of silently getting 4px corners and default colours.
3. Give `ConversationInput` one documented composer variant: same fill/focus/padding tokens as the theme, pill radius allowed, but no third border rule. Route its hint and focus colours through the theme as well.
4. Ban per-call-site `fillColor`/`filled` overrides outside the theme (question card, practice answer card) and delete the redundant `isDense: true` where it double-shrinks the theme padding.

## Acceptance
- [ ] Phone 375px: planner form fields, practice answer field and the mentor/tutor composer share one fill, one focus ring and one padding rule (only the composer's pill radius may differ); no field renders Material's bare 4px outline.
- [ ] Desktop 1200px+: same treatment, and the planner's dropdown and text fields line up on the same corner and height grid.
- [ ] Light and dark: filled fields read as elevated in both themes (no fill darker than the scaffold surface in dark mode).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
