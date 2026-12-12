# Mentor suggested-action error card is pinned above the conversation with no dismiss action

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_1920_light.png (1920px desktop, es)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildSuggestedActionError ~lines 1162-1199; sibling _buildSuggestedActionCard ~lines 1128-1160; render slot ~lines 826-829; _loadSuggestedAction ~lines 255-275)
- lib/l10n/app_en.arb / lib/l10n/app_es.arb (errorOccurred, retry, dismiss)

## Current
Every mentor render opens with a full-width `errorContainer` Card ("An error occurred. Please try again." / "Ocurrió un error. Intente de nuevo." + Retry) pinned above the conversation in the body Column (`mentor_screen.dart:826-829`), even though the mentor initialized and the welcome conversation renders normally below it. The card has no close action, unlike the sibling suggested-action card in the exact same slot, which carries `IconButton(Icons.close)` (lines 1150-1154). `_loadSuggestedAction` sets `_suggestedActionError = true` on any failure - both `actionResult.isFailure` and thrown exceptions - and it runs post-frame on first open and after every message, so one transient failure permanently consumes ~100 dp at phone width until a Retry happens to succeed. At 768/1200 the card stretches across the whole 840 dp form column while the chat bubble beside it is ~280 dp, making the error the visually dominant element of an otherwise healthy screen.

## Proposed
Widget-level change in `mentor_screen.dart`:
- Give `_buildSuggestedActionError` the same close affordance as `_buildSuggestedActionCard`: an `IconButton(Icons.close, tooltip: l10n.dismiss)` that clears `_suggestedActionError`.
- Prefer treating suggestion failures as non-blocking: keep the last successful suggestion (or nothing) and retry silently on the next refresh instead of pinning a banner on first open. If the banner stays, surface it only after a user-initiated action and auto-hide it when a later load succeeds.
- Keep the error icon, `errorContainer` fill and Retry button unchanged.

## Acceptance
- [ ] Phone 375px: the suggestion error card can be dismissed via its close button and no longer occupies space above the conversation afterwards, in `en` and `es`
- [ ] Desktop 1200px+: same dismiss behaviour; the card no longer dominates the layout when the chat is healthy
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
