# Remaining Semantics wrappers duplicate their child labels in practice and tutor

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-034028-10a52e29/practice_modes_en_375_light.png (375px phone)
- build/screenshots/20261213-034028-10a52e29/practice_modes_es_375x2.0_dark.png (375px phone, es, text scale 2.0, dark)
- build/screenshots/20261213-034028-10a52e29/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261213-034028-10a52e29/tutor_screen_es_375x2.0_dark.png (375px phone, es, text scale 2.0, dark)
- build/screenshots/20261213-034028-10a52e29/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (PracticeModeCard.build, outer Semantics ~line 65)
- lib/core/widgets/conversation_input.dart (ConversationInput._buildActionButton, Semantics ~line 80; IconButton tooltip ~line 108)
- lib/features/teaching/presentation/widgets/voice_bar.dart (VoiceBar.build, root Semantics ~line 151; mic Semantics ~line 195 + tooltip ~line 204; cancel Semantics ~line 208)
- lib/features/teaching/presentation/tutor_screen.dart (_buildPhaseIndicator, Semantics ~line 1086; Text ~line 1098)

## Current
The same root cause fixed earlier in `sk-vis-system-duplicate-semantics-labels`,
`sk-vis-system-practice-nav-duplicate-semantics` and
`sk-vis-system-planner-duplicate-semantics` is still present in four widgets: a
`Semantics` wrapper supplies a label that its descendants already expose, Flutter
absorbs the child configuration into the wrapper and concatenates the labels with a
newline, so assistive tech reads everything twice.
- `PracticeModeCard`: `Semantics(button: true, label: '$title, $subtitle[, $badge]')`
  wraps an `InkWell` containing `Text(title)`, `Text(subtitle)` and the `StatusBadge`
  text -> e.g. "Quick Practice, 10 random questions, Quick Practice, 10 random
  questions" (es: "Práctica rápida, 10 preguntas aleatorias, Práctica rápida, ...").
- Send button: `Semantics(label: label)` wraps `IconButton.filled(tooltip: label)`
  -> "Send, Send, button" (es: "Enviar, Enviar, botón"); while loading the spinner's
  live-region "Sending" is absorbed into the same node as well.
- `VoiceBar`: the root `Semantics(container: true, label: voiceInput)` announces
  "Voice input" for the bar, then the mic's `Semantics(label: voiceInput)` around
  `IconButton(tooltip: voiceInput)` announces it twice more; the cancel button
  repeats "Cancel" the same way.
- Tutor phase chip: `Semantics(label: phaseLabel, header: true)` wraps a Row whose
  only text is `Text(phaseLabel)` -> "Teaching, Teaching" (es: "Enseñanza,
  Enseñanza").
These are semantics-only defects (pixels unchanged), so the goldens look correct
while VoiceOver/TalkBack output is noisy and confusing.

## Proposed
Widget-level, using the pattern from the earlier fixes:
- `PracticeModeCard`: add `excludeSemantics: true` to the existing `Semantics`
  (it already builds a combined label), or drop the wrapper and let the card text speak.
- Send button: drop the outer `Semantics` (the `IconButton` tooltip and enabled state
  already name and describe it); if a distinct label is wanted use
  `Semantics(container: true, excludeSemantics: true, label: ...)`.
- `VoiceBar`: remove the root label (the controls name themselves) and drop the
  mic/cancel wrappers - their tooltips already supply the names.
- Phase chip: keep `header: true` but drop `label:` (the `Text` supplies it), or set
  `excludeSemantics: true`.
No visible text or layout change.

## Acceptance
- [ ] Phone 375px: `SemanticsTester` shows the practice mode card label once, the send button "Send" once, the idle mic "Voice input" once and the phase chip "Teaching" once in `en`; the `es` equivalents also appear exactly once
- [ ] Desktop 1200px+ and text scale 2.0: the same single announcements; tutor and practice goldens unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)

## Gate verdict

**BLOCKED**. The diff exceeds the issue's requested scope, “No visible text or layout change.” The tutor screen includes visible changes from other work, and the gate's `git add lib test` would also collect unrelated edits such as `lib/core/data/database_migration.dart`.

```diff
lib/features/teaching/presentation/tutor_screen.dart (_buildTimeEndedBanner)
-              color: Theme.of(context).colorScheme.error,
+              color: Theme.of(context).colorScheme.onErrorContainer,
lib/features/teaching/presentation/tutor_screen.dart (empty conversation)
-      return const TutorEmptyConversation();
+      return TutorEmptyConversation(onAsk: _inputFocusNode.requestFocus);
```

Isolate the changes to semantics for the practice card, send control, voice bar, and tutor phase heading with their regression tests in a clean checkout. Keep the banner styling and empty-conversation UI and its tests with their respective changes. Rerun the same checks on that isolated diff.

The shared worktree passed analysis for 10 files, all 100 affected widget tests, and all 53 checks in the practice and tutor golden suites.
