# Mentor empty-state feature chips truncate English labels at 1.0x

Status: claimed by codex-dec13 at 2026-12-13T00:12:25Z
Shard: system
Screenshots:
- build/screenshots/20261212-203008-0a646ca1/mentor_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-203008-0a646ca1/mentor_empty_es_375_light.png (375px phone)
- build/screenshots/20261212-203008-0a646ca1/mentor_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-203008-0a646ca1/mentor_empty_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-203008-0a646ca1/mentor_empty_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildFeatureChip, ~line 1762; fixed width at line 1768)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, ~line 4; footer Wrap)

## Current
In the mentor empty state, the three feature chips are each forced into a fixed
`SizedBox(width: 148 * textScaler.scale(14) / 14)` with a single-line ellipsized
label. At 1.0x text scale the English "View Progress" label renders as
"View Progr..." on phone (375) and desktop (1200), light and dark, while the
shorter Spanish "Ver progreso" fits. At 2.0x the English label fits, because the
SizedBox width doubles with the text scale but the icon, avatar and chip padding
do not - which shows the width formula is the problem, not the label length.
This is the only truncated label found by an OCR sweep of every `_en_375_light`
golden in this run.

## Proposed
Widget-level fix in `_buildFeatureChip`: stop hard-coding 148dp. Either let each
`ActionChip` size to its content inside the `Wrap` (drop the `SizedBox`, keep
`maxLines: 1` only as a safety net), or measure the three localized labels once
with a `TextPainter` at the current text scale and use the widest result
(+ icon and chip paddings) as a shared width so the chips stay equal-width but
never ellipsize. Keep the default Material padded tap target (>= 48dp). Spanish
and English should both render fully at 1.0x and 2.0x.

## Acceptance
- [ ] Phone 375px: "Schedule", "View Progress", "Study topics" (en) and "Agendar", "Ver progreso", "Elegir tema" (es) all render in full - no ellipsis - at 1.0x and 2.0x text scale, light and dark
- [ ] Desktop 1200px+: same labels full, chips do not stretch to full width
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
