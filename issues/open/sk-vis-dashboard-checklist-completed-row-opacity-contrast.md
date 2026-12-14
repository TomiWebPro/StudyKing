# Completed checklist rows fade to 60% opacity, dropping text below WCAG AA

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (checklist row `Semantics` ~197-201, `AnimatedOpacity` ~202-204, leading 48dp box ~221-244)

## Current
Every completed "Getting Started" row is wrapped in
`AnimatedOpacity(opacity: item.completed ? 0.6 : 1.0)` (line 204). Sampling the
unfaded row colors from dashboard_screen_en_375_light.png gives title `#192D2C`
and subtitle `#00665D` on the white card; blended at 60% opacity they become
**4.03:1** (title) and **2.87:1** (subtitle) - both under the 4.5:1 AA minimum for
normal-size text. The completed check glyph (`primary` on `primaryContainer`,
also at 0.6) falls under the 3:1 non-text minimum. So as soon as a step is done,
its row becomes the faintest text on the screen.

The same `Semantics` wrapper sets `button: true` unconditionally while
`InkWell.onTap` is `null` for completed steps (`item.completed ? null : item.onTap`,
line 200), so screen readers announce a button that does nothing when activated.

No current golden renders a completed row (the dashboard fixture resolves the
checklist with nothing completed), so the faded state is invisible in the PNG
matrix - the accessibility contrast gate never sees it either.

## Proposed
Widget-level, in `empty_dashboard_checklist.dart`:
- Stop fading the whole row. Keep text at full opacity and express completion with
  a muted-but-AA color (e.g. `onSurfaceVariant` at full alpha), a check badge
  and/or strikethrough.
- If dimming is kept, clamp the opacity so every text stays >=4.5:1 and the icon
  >=3:1 (measured: title needs ~0.75+, subtitle needs higher), and verify in dark
  theme too.
- Replace `button: true` with `button: !item.completed` (or pass `enabled: false`)
  so completed rows are not announced as actionable.
- Add a golden variant with one completed step (en/es, light/dark) so the state
  is pixel-covered.

## Acceptance
- [ ] Phone 375px: completed-row title/subtitle >=4.5:1 and check icon >=3:1 in light and dark
- [ ] Desktop 1200px+: same
- [ ] Semantics: a completed row is not exposed as an enabled button
- [ ] New golden covers a completed row (en + es, light + dark)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
