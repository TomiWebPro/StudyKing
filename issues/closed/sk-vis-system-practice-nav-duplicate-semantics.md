# Practice Previous/Next buttons announce their labels twice

Status: claimed by codex at 2026-12-12T19:13:26Z
Shard: system
Screenshots:
- build/screenshots/20261212-111035-b3466b63/lesson_navigation_rtl_en_375_light.png (375px phone)
- build/screenshots/20261212-111035-b3466b63/lesson_navigation_rtl_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-111035-b3466b63/lesson_navigation_rtl_es_375_light.png (375px phone, es)
Source:
- lib/features/practice/presentation/widgets/practice_session_nav_buttons.dart (PracticeSessionNavButtons, Semantics ~lines 25-34 and 39-47)

## Current
Both nav buttons are wrapped in `Semantics(label: l10n.previous/next)` while the
`ElevatedButton.icon` inside already exposes the same `Text(l10n.previous/next)`
label. Flutter merges the outer annotation into the button node and concatenates
the labels with a newline (`SemanticsConfiguration.absorb`), so assistive tech
announces "Previous, Previous, button" / "Next, Next, button" (es: "Anterior,
Anterior, botón" / "Siguiente, Siguiente, botón"). The RTL golden renders this
exact widget pair (LessonListItem + PracticeSessionNavButtons) in the practice
and exam session layouts; the pixels look correct, so no golden can catch it.
The existing widget test only checks the visible Text, not the semantics tree.

## Proposed
Widget-level change: drop the two outer `Semantics` wrappers and let the button's
own label be the accessible name; the disabled state is already conveyed by
`onPressed: null` on the `ElevatedButton`. If a distinct announcement is wanted
(e.g. "Previous question"), use
`Semantics(container: true, excludeSemantics: true, label: ...)` so the child
text is replaced instead of concatenated. No visible change.

## Acceptance
- [ ] Phone 375px: a `SemanticsTester` expectation in practice_session_nav_buttons_test.dart shows exactly one label per button - "Previous" / "Next" in `en`, "Anterior" / "Siguiente" in `es` - with no repeated text
- [ ] Desktop 1200px+: same single-label expectation for the side-by-side Row layout
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
