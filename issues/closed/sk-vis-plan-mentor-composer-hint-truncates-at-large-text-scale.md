# Mentor composer hint is ellipsized mid-word at 1.5x/2.0x text scale

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: plan
Screenshots:
- build/screenshots/20261212-044206-16164d32/mentor_screen_en_375x1.5_light.png (375px phone, 1.5x text)
- build/screenshots/20261212-044206-16164d32/mentor_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-044206-16164d32/mentor_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-044206-16164d32/mentor_screen_en_375_light.png (375px phone, 1.0x reference)
Source:
- lib/core/widgets/conversation_input.dart (ConversationInput, `InputDecoration(hintText: …, hintMaxLines: 1)`, ~lines 179-180)
- lib/features/mentor/presentation/mentor_screen.dart (MentorScreen passes `hintText: l10n.askMentorAnything`, ~line 885)

## Current
At 1.0x the composer hint reads in full: "Ask your mentor anything..." (ink x=65..475 device px on the 750px-wide PNG). At 1.5x it becomes "Ask your mentor anyt..." and at 2.0x "Ask your mento..." (es 2.0x: "Pregúntele a su..."), i.e. the hint is cut mid-word with an ellipsis. Measured at 2.0x, the hint ink ends at x≈561 while the field's inner text area ends at x≈610, and the field itself has grown to 116 (1.5x) / 140 (2.0x) device px tall - so there is vertical room, but `hintMaxLines: 1` forces the hint to stay on one line regardless of scale. The hint no longer communicates what the field is for once the user has scaled text up.

## Proposed
Keep the single-line hint at default scale (this preserves the fix for the phone-width tutor composer: `sk-vis-flows-tutor-composer-hint-wraps-at-phone-width`), but make it scale-aware in `ConversationInput`: when `MediaQuery.textScalerOf(context).scale(14)` leaves less than the hint's intrinsic width, allow the hint up to 2 lines (e.g. `hintMaxLines: textScaler.scale(1) > 1.3 ? 2 : 1`) or swap to a shorter localized hint. Widget-level change in `conversation_input.dart`; no screen layout changes, and mentor/tutor/quick-guide all inherit it.

## Acceptance
- [ ] Phone 375px at 1.0x: hint stays on one line in en and es (no regression of the tutor phone-width wrap issue)
- [ ] Phone 375px at 1.5x/2.0x: en hint is not truncated mid-word - it either wraps to at most 2 lines or a shorter string is shown; es is not truncated either; no RenderFlex overflow
- [ ] Desktop 1200px+: unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
