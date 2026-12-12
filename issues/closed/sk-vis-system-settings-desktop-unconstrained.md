# Settings screen is unconstrained at desktop width

Status: claimed by codex-study at 2026-12-12T10:39:35Z
Shard: system
Screenshots:
- build/screenshots/20261212-081617-a1ecbc59/app_shell_settings_en_375_light.png (375px phone)
- build/screenshots/20261212-081617-a1ecbc59/app_shell_settings_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-081617-a1ecbc59/app_shell_settings_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/settings/presentation/settings_screen.dart (SettingsScreen._buildSettingsBody, ListView ~line 172)
- lib/core/utils/responsive.dart (ResponsiveUtils.formMaxWidth = 840, ~line 35)

## Current

At 1200px the Settings screen is a bare full-width `ListView`: tiles span the whole
viewport, so a row's title sits at the left gutter (x≈89) while its trailing chevron
ends near x≈1150, leaving ~1000dp between a label and its affordance. Every other
section caps its content column (planner 840, flows 1024, dashboard 1120), so Settings
is the only screen that stretches edge to edge on desktop. On the 375px render nothing
is wrong; the defect only appears at desktop width.

## Proposed

Widget-level fix in `_buildSettingsBody`: wrap the `ListView` in
`Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: ResponsiveUtils.formMaxWidth), child: ...))`
and keep `ResponsiveUtils.listPadding(context)` inside the ListView. This is a no-op
below 840dp (phone unchanged) and aligns Settings with the planner's existing measure.

## Acceptance

- [ ] Phone 375px: pixel-identical to the current render (no change below 840dp)
- [ ] Desktop 1200px+: content column centered at ≤840dp; title→chevron distance is no longer ~1000dp; left/right gutters match the planner screen's 840dp column
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
