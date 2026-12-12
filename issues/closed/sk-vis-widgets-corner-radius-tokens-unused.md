# Corner radii are hard-coded per surface and AppRadius is unused

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-093258-cc0b33e4/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/planner_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/constants/app_radius.dart (AppRadius, ~lines 6-16)
- lib/core/theme/app_theme.dart (CardTheme 12, ~line 52; FilledButton 8, ~line 77; FAB 16, ~line 112; Dialog 16, ~line 129; InputDecoration 8, ~lines 139-158)
- lib/core/widgets/conversation_input.dart (chat composer, ~lines 152-160)
- lib/features/practice/presentation/widgets/practice_session_question_card.dart (answer fields 12, ~lines 44 and 63; card 12, ~line 125)
- lib/features/practice/presentation/widgets/confidence_selector.dart (24, ~line 76)
- lib/features/planner/presentation/widgets/plan_summary_card.dart (16, ~line 24)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (16 with 4px tail, ~lines 58-61)
- lib/features/practice/presentation/screens/review_answers_screen.dart (only production AppRadius use, ~line 66)

## Current
The same UI roles get different corner radii depending on which file builds them:
- Cards: 12 everywhere via `CardTheme`, except `PlanSummaryCard` at 16 and the practice question card at 12 on a hand-rolled `Container`; chat bubbles are 16 with a 4px tail.
- Inputs: 8 via `InputDecorationTheme` (planner form), but 12 for practice answer fields and 24 for the shared chat composer (`ConversationInput`) and the confidence selector.
- Dialogs/FAB at 16, SnackBar at 8, heatmap cells at 2, weak-area rows at 4.
`AppRadius` already defines the intended scale (4/8/12/16/24) but a grep of `lib/` shows it is referenced by exactly one production call site, so every surface hard-codes its own number.

## Proposed
Adopt `AppRadius` as the single source of truth (optionally exposed through a `ThemeExtension`): cards → `md` (12), standard text fields → `sm` (8), dialogs/FAB → `lg` (16), pill controls (chat composer, confidence chips) → a documented `pill`/`xl` (24), small indicators → `xs` (4). Replace the literal `BorderRadius.circular(...)` values that map to those roles, and make `PlanSummaryCard` and the practice answer fields use the same token as their siblings. Widget-level scope; the theme change covers most of the app in one place.

## Acceptance
- [ ] Phone 375px: card corners are identical on dashboard, planner, mentor, practice and lessons; practice answer fields match the planner form fields; chat composer stays a documented pill.
- [ ] Desktop 1200px+: same radii as phone (radius does not change with breakpoint), and no surface uses a literal outside the `AppRadius` scale.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
