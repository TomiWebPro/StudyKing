# Shared core widgets have no isolated goldens - all 24 are only verified through screens
Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-041804-8761c967/lessons_loading_en_375_light.png (CardListSkeleton only in situ)
- build/screenshots/20261214-041804-8761c967/practice_screen_en_375_light.png (SectionHeader, StatusBadge only in situ)
- build/screenshots/20261214-041804-8761c967/overlay_confirmation_en_375_light.png (dialog_utils only in situ)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_1200_light.png (StudyChart/ChartLegend, AnimatedBarChart, MetricCard only in situ)
- build/screenshots/20261214-041804-8761c967/daily_activity_heatmap_en_375_light.png (reference: one of only three widgets that does have a dedicated golden)
Source:
- lib/core/widgets/ (24 shared widgets: section_header, status_badge, error_retry_widget, empty_state_widget, loading_indicator, chart_legend, study_chart, animated_bar_chart, metric_card, stat_tile, conversation_input, gradient_container, screen_app_bar, row_leading, shimmer_widget, dialog_utils, snackbar_utils, ...)
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (the widget-golden pattern to replicate: visualMatrix + renderWidgetToPng)
- test/features/dashboard/presentation/widgets/summary_row_golden_test.dart
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart
- test/features/visual_states_golden_test.dart (covers screens/overlays only, not individual shared widgets)

## Current
This run exports 882 PNGs, and not one of them renders a core shared widget in isolation: `find test -name '*golden*test.dart'` lists 10 golden suites, all for screens, overlays or three feature widgets (nav card, summary row, heatmap). Every widget in `lib/core/widgets/` - including the ones with open shard issues such as SectionHeader, StatusBadge, ErrorRetryWidget, EmptyStateWidget, CardListSkeleton, ChartLegend and ConversationInput - is only exercised indirectly through a screen that happens to use it, so a regression is caught only if that screen is goldened at the affected size/theme/text scale (many are not: 768px is 1x-only, dark is never swept at 2x, and several screens have no golden at all).

## Proposed
Widget-level, test-only: add golden suites under `test/core/widgets/` for the shared widgets, following `dashboard_nav_card_golden_test.dart` (`visualMatrix` with en/es x 375/1200 x light/dark, plus a phone-width 2.0x text-scale sweep). Prioritise the widgets that already carry open shard issues. Do not restyle the widgets - this issue is coverage only, so that future scouts can cite an isolated PNG per widget instead of inferring from a screen.

## Acceptance
- [ ] Phone 375px: each prioritised shared widget has an isolated golden in en and es, light and dark, plus a 2.0x text-scale cell
- [ ] Desktop 1200px+: same widgets render with no overflow or clipping
- [ ] No `flutter analyze` warnings; new golden tests pass
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides where a widget needs providers, i18n rules)


## Gate verdict

**BLOCKED.** The relay export skips the new suite, so its screenshot runs still lack the isolated phone and desktop goldens the issue calls for. At `.opencode/agents/sk-vis-export.md:17`, discovery is limited to `test/features`. The PowerShell equivalent has the same limit at `scripts/generate_screenshots.ps1:8`.

```console
$ find test/features -name '*_golden_test.dart' | sort | grep -Fx test/core/widgets/shared_widgets_golden_test.dart
# No output. grep exits 1.
$ find test -name '*_golden_test.dart' | sort | grep -Fx test/core/widgets/shared_widgets_golden_test.dart
test/core/widgets/shared_widgets_golden_test.dart
```

Keep the suite under `test/core/widgets` and point golden discovery at `test` in both exporters. Verify that export includes `section_header_es_375x2.0_dark.png` and `section_header_en_1200_light.png`.

Scoped `flutter analyze` reported `No issues found!`. The new golden suite reported `+92: All tests passed!` against local baselines. The shared `master` worktree also has 180 changed or untracked entries under `lib/` and `test/`, including unrelated work such as `lib/core/data/database_migration.dart`. Leave only this issue’s `lib/` and `test/` changes in the gate checkout on `master` so the prescribed staging command can commit the issue by itself.


## Gate verdict

**BLOCKED.** The 375px 2× SectionHeader golden captures a clipped heading in both locales. In `build/screenshots/20261214-090507-62c22228/section_header_es_375x2.0_dark.png`, only “Próxima” and the top of the next glyph are visible, and “lecciones” is absent. The English dark cell cuts off after “Upcomin” and the top of the next glyph. Both exports are byte-identical to their local comparison baselines. At `test/core/widgets/shared_widgets_golden_test.dart:31`, the 112dp fixture height leaves 72dp for the title after the 16dp top and bottom insets and the header's 8dp bottom spacing.

Increase the SectionHeader fixture's phone viewport height enough for the full wrapped heading in both locales. Update the baselines and check the whole heading in the 375px 2× light and dark captures. Keep the production widget unchanged for this coverage issue.

Both exporters now discover the suite. Scoped analysis reported `No issues found!` and the isolated suite reported `+92: All tests passed!`.

The prescribed commit would also pick up unrelated work on master. `git add --dry-run lib test` reports 183 entries, including `lib/core/data/database_migration.dart` and `test/core/data/database_migration_test.dart`. The tracked PowerShell discovery fix in `scripts/generate_screenshots.ps1` is outside that staging command. Hand off this issue in an isolated master checkout and account for the exporter fix in the handoff so the committed state keeps both discovery paths.
