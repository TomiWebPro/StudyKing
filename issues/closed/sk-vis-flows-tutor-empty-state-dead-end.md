# Tutor empty conversation is a bare "Starting your lesson..." dead end

Status: claimed by sk-fixer-5h at 2026-12-13T23:42:27Z
Shard: flows
Screenshots:
- build/screenshots/20261213-225656-6d78b124/tutor_empty_en_375_light.png (375px phone)
- build/screenshots/20261213-225656-6d78b124/tutor_empty_es_375_light.png (375px phone, es)
- build/screenshots/20261213-225656-6d78b124/tutor_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-225656-6d78b124/tutor_loading_en_375_light.png (375px phone, sibling loading state for comparison)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (TutorEmptyConversation, ~lines 1370-1376)
- lib/features/teaching/presentation/tutor_screen.dart (_buildMessageList empty branch, ~lines 1229-1231)
- lib/features/teaching/presentation/tutor_screen.dart (TutorLoading, ~lines 1378-1398)

## Current
When the message list is empty, the whole body is a single centred text line:
"Starting your lesson..." (`Iniciando su lección...` in es). Measured on
`tutor_empty_en_375_light.png` (750x1600 device px), the only painted content
besides the app bar is that one line at y≈845-872 - no spinner, no button, no
composer. The sibling `TutorLoading` state for the same "nothing to read yet"
situation (`tutor_loading_en_375_light.png`) renders a spinner + "Loading..."
plus a Cancel button, so the empty state both looks stalled and offers no way
out, while its copy claims a lesson is starting although nothing indicates
progress. At 1200px the same bare line is the entire screen.

## Proposed
Widget-level in `TutorEmptyConversation`: mirror the `TutorLoading` structure -
a visible progress indicator (spinner or the tutor's own loading shimmer) above
the text, and the same Cancel/back action (or a primary "Start lesson" action)
so the user is not stranded. Use distinct l10n strings for "starting" vs
"empty" instead of showing `startingLesson` for an empty conversation, and keep
the text centred in the chat column at all widths.

## Acceptance
- [ ] Phone 375px en+es: the empty-conversation state shows a visible progress indicator or an explicit action - never a bare text line - and stays readable at 1.0x and 2.0x text scale
- [ ] Desktop 1200px+: same treatment, content centred within the chat column
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
