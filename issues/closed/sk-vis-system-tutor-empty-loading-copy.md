# Tutor empty conversation shows a loading string, with no icon, title or action

Status: claimed by sk-fixer-5h at 2026-12-13T23:41:24Z
Shard: system
Screenshots:
- build/screenshots/20261213-015452-15534b46/tutor_empty_en_375_light.png (375px phone)
- build/screenshots/20261213-015452-15534b46/tutor_empty_es_375_light.png (375px phone, es)
- build/screenshots/20261213-015452-15534b46/tutor_empty_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (TutorEmptyConversation, ~line 1370; returned from _buildMessageList ~line 1229)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget - the shared empty-state surface used by every other screen)
- lib/l10n/app_en.arb (startingLesson, ~line 2545 - ARB description says "Loading message while lesson initializes")

## Current
When the tutor has initialized but the conversation has no messages, the body is a single centered line: "Starting your lesson..." (es: "Iniciando su lección...") - a bare `Text` with no icon, no title treatment and no action. At 1200px it is a lone short line in the middle of a 1200x800 canvas. It is the only empty state in the app that is bare text: lessons, planner, mentor, practice, subjects, sessions and quick guide all render `EmptyStateWidget` (icon + title + optional subtitle/action), and `startingLesson` is described in the ARB file as a *loading* message while the real loading state (`TutorLoading`, ~line 1378) already renders separately.

## Proposed
Widget-level change in `TutorEmptyConversation`:
- Replace the bare `Text` with `EmptyStateWidget(icon: Icons.chat_bubble_outline, title: <new tutorEmptyTitle>, subtitle: <new tutorEmptyHint>, actionLabel: <new tutorEmptyAction>, onAction: <focus the composer>)`.
- Add the three new keys to `app_en.arb`/`app_es.arb`; stop reusing `startingLesson` for a settled empty state.
- Keep the composer and progress header unchanged; `EmptyStateWidget` already caps at 520dp, so the desktop layout stays inside the content column.

## Acceptance
- [ ] Phone 375px: tutor_empty shows icon + title + at least one action in en and es; no loading string is shown after initialization completes
- [ ] Desktop 1200px+: the empty state stays inside the content column and is no longer a bare line in a 1200x800 canvas
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
