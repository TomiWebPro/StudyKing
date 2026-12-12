# Mentor loading state is a blank page with a lone spinner

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: plan
Screenshots:
- build/screenshots/20261212-024849-8a9285ac/mentor_loading_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-024849-8a9285ac/mentor_loading_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-024849-8a9285ac/mentor_loading_en_375_light.png (375px phone)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_MentorScreenState.build, ~line 819)
- lib/core/widgets/loading_indicator.dart (LoadingIndicator, ~line 24)

## Current
While the mentor initializes, the body renders `const Expanded(child: LoadingIndicator())` with no `message`. `LoadingIndicator` only renders text when `message != null`, so the golden shows the app bar plus a single 36px indeterminate spinner floating in an otherwise blank page — at 1200px that is a spinner in a large empty area with no hint of what is loading or what will appear. The semantics label falls back to the localization, but there is nothing visual to communicate progress or structure.

## Proposed
Give the loading state visible structure. Minimal widget-level fix: `Expanded(child: LoadingIndicator(message: l10n.loading))` so the spinner is paired with the localized "Loading…"/"Cargando…" text. Better: a small chat skeleton inside the existing 840px column (e.g. 2–3 shimmer message-bubble placeholders plus a disabled composer hint) so the page previews the mentor layout instead of empty space. Keep the existing live-region semantics.

## Acceptance
- [ ] Phone 375px: loading state shows the spinner plus localized loading text (or skeleton) with no overflow in en and es.
- [ ] Desktop 1200px+: same, and the loading content stays within the 840px column instead of floating in dead space.
- [ ] Light and dark themes: text/skeleton contrast is readable.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
