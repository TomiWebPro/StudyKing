# Shell destination labels change between phone bar and desktop rail

Status: claimed by codex-study at 2026-12-12T10:39:35Z
Shard: system
Screenshots:
- build/screenshots/20261212-055609-815827d3/app_shell_en_375_light.png (375px phone)
- build/screenshots/20261212-055609-815827d3/app_shell_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-055609-815827d3/app_shell_es_375_light.png (375px phone, es)
- build/screenshots/20261212-055609-815827d3/app_shell_es_1200_light.png (1200px desktop, es)
Source:
- lib/main.dart (`_buildDestinations`, ~lines 371-406)
- lib/l10n/app_en.arb (`homeTab`, `dashboard`, `focusTab`, `focusMode`)
- lib/l10n/app_es.arb (`homeTab`, `dashboard`, `focusTab`, `focusMode`)

## Current
The same destinations are named differently depending on viewport width. On the 375px phone bar the first and fifth destinations read "Home" and "Focus"; on the 1200px NavigationRail the same destinations read "Dashboard" and "Study" (Spanish: "Inicio" → "Panel", "Estudio" → "Estudio"). OCR of the rendered PNGs confirms both label sets. Worse, the phone destination's tooltip is always the wide-layout string: `tooltip: l10n.focusMode` ("Study") while the visible label is "Focus" (main.dart:403-404), so assistive tech announces a different name than the one displayed. This is a leftover inconsistency from the earlier bottom-nav cleanup (six tabs → five, alwaysShow).

## Proposed
Use one label per destination at all widths. Remove the `isWideScreen ? ... : ...` ternaries in `_buildDestinations` and use a single string per destination ("Study" for the focus tab at both widths, or keep "Focus" everywhere and align `focusMode`), and make each tooltip equal its visible label. If shorter phone labels are truly needed for space, add dedicated short-label ARB entries instead of reusing a different semantic string as the tooltip. Widget-level change confined to `lib/main.dart` + ARB.

## Acceptance
- [ ] Phone 375px: every bottom-nav destination's visible label equals its tooltip/semantics label (en and es).
- [ ] Desktop 1200px+: the rail uses the same label per destination as the phone bar (no "Home"/"Dashboard" or "Focus"/"Study" split).
- [ ] Spanish follows the same rule ("Inicio"/"Panel"), and no label is clipped at 375px.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
