# Spanish tutor goldens render English lesson content

Status: claimed by codex-dec13 at 2026-12-13T00:11:57Z
Shard: flows
Screenshots:
- build/screenshots/20261212-220541-cf31b251/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-220541-cf31b251/tutor_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-220541-cf31b251/tutor_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-220541-cf31b251/tutor_screen_en_375_light.png (en reference)
Source:
- test/features/teaching/presentation/tutor_screen_golden_test.dart (_FakeLlmService.chatStream, ~lines 83-117)
- lib/features/teaching/services/conversation_manager.dart (_streamReply, chatStream call ~line 682)
- lib/features/teaching/services/prompts/prompts.dart (ConversationPromptSet.tutorMessage, ~line 103)

## Current
Every `tutor_screen_es_*` PNG shows English lesson content inside Spanish chrome: the heading "Linear functions", the body "The slope of y = 2x + 1 is 2. Every time x increases by one, y increases by two.", the chart title "Comparing slopes" and the question "Which line represents the equation?" appear next to "45 min restantes", "Ver datos" and "Escriba su mensaje...". The fake LLM only returns its Spanish fixture when `localeName == 'es'`, but `ConversationManager` calls `_llmService.chatStream()` without forwarding `localeName`, so it defaults to `'en'` (llm_chat_service.dart `_chat`, `systemPrompt ?? defaultSystemPromptForLocale(localeName)`). Production output is still Spanish because `ConversationPromptSet` embeds `l10n.languageInstruction(localeName)` in the system prompt, so this is a golden-fidelity gap rather than a user-facing language bug: the es goldens never render the longer Spanish copy they claim to cover, and es-specific wrapping in the chart card, table headers and question text goes untested.

## Proposed
Test-level change only, no production behaviour change: make the golden fake locale-aware (pass the test locale into `_FakeLlmService`, or branch on the Spanish language instruction already present in `systemPrompt`) so the `es` matrix renders the existing Spanish fixture string ("## Funciones lineales", "La pendiente de ...", "¿Cuál de las dos rectas representa la ecuación?"). Optionally also pass `localeName: localeName` in `ConversationManager`'s `chat`/`chatStream` calls so fakes that key off the parameter behave like the real LLM; that call is a no-op in production because a system prompt is always supplied. Regenerate the es tutor baselines and fix any wrapping/overflow the longer Spanish copy exposes.

## Acceptance
- [ ] Phone 375px: `tutor_screen_es_375_light.png` shows Spanish lesson copy ("Funciones lineales", "La pendiente de...", "¿Cuál de las dos rectas representa la ecuación?"); the `en` golden is unchanged
- [ ] Desktop 1200px+ and 2.0x sweep: same Spanish content, with no clipped or overflowing text in the chart card, table or question
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
