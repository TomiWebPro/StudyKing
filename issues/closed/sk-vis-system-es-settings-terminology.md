# Spanish names the Settings screen two different ways ("Ajustes" vs "Configuración")

Status: claimed by codex at 2026-12-12T19:30:37Z
Shard: system
Screenshots:
- build/screenshots/20261212-194700-1f1b4e98/mentor_error_es_375_light.png (375px phone)
- build/screenshots/20261212-194700-1f1b4e98/mentor_error_es_375_dark.png (375px phone)
- build/screenshots/20261212-194700-1f1b4e98/mentor_error_es_1200_light.png (1200px desktop)
Source:
- lib/l10n/app_es.arb (`settings` ~line 134, `checkApiSettingsHint` ~line 363, `goToSettings` ~line 3150)
- lib/features/mentor/presentation/mentor_screen.dart (mentor error card, ~lines 895-907)

## Current
In the mentor error surface, the hint says "Revisa la configuración de la API en Ajustes e inténtalo de nuevo." while the button directly below says "Ir a configuración". The screen the button opens is itself titled "Ajustes" (`settings`), so the hint and the CTA name the same destination differently. English is consistent: "Check your API configuration in Settings and try again." / "Go to Settings". The same mix exists elsewhere in Spanish: `mentorInitFailed` and `tutorInitFailed` say "Ve a Configuración", `modelNotConfigured` says "Vaya a Configuración", `viewInSettings` is "Abrir configuración", while `errorApiKeyMissing` says "Configúrela en Ajustes".

## Proposed
Pick one user-facing name for the destination and use it everywhere. Since the screen title is "Ajustes", reference the screen as "Ajustes" and keep "Configuración" only for settings content (e.g. "Configuración de IA", "Configuración de API"). Concretely in `lib/l10n/app_es.arb`: `goToSettings` → "Ir a Ajustes"; align `mentorInitFailed`, `mentorInitFailedHint`, `tutorInitFailed`, `modelNotConfigured`, `viewInSettings` and the backup hints; regenerate l10n. System-level i18n copy fix, no layout change.

## Acceptance
- [ ] Phone 375px: mentor error es shows the hint naming "Ajustes" and the CTA "Ir a Ajustes" — no mixed terminology within one surface
- [ ] Desktop 1200px+: same strings, no new overflow or truncation (the replacement is not longer than the current text)
- [ ] `grep -n 'Configuración' lib/l10n/app_es.arb` only matches settings-content strings, not references to the destination screen; en/es key parity preserved
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n rules, hand-written fakes, Riverpod overrides)
