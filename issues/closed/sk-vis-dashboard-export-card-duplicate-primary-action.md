# Export card duplicates its primary action (heading = button label, PDF offered twice)

Status: claimed by codex-dec13 at 2026-12-13T00:00:43Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-000043-263f1012/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261213-000043-263f1012/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/export_section.dart (ExportSection, ~line 39-55)
- lib/features/dashboard/presentation/widgets/export_section.dart (ExportSection, ~line 67-71)

## Current

In the export card, the `titleMedium` heading **"Export comprehensive report"** is immediately followed by a full-width `FilledButton.icon` whose label is the **identical string** "Export comprehensive report" (PDF icon). The same card then offers an "Export PDF" `TextButton` that calls the same `_exportPDF` handler, so one action is presented three times (heading, filled CTA, text CTA) with no hierarchy. This renders the same at 375px and 1200px (checked in both PNGs).

## Proposed

Widget-level change in `ExportSection`:
- Drop the standalone heading (the card already sits in a labelled dashboard section), or keep it and rename the filled button to an actionable label such as "Download PDF report" (add a new ARB key, do not hardcode).
- Remove the duplicate "Export PDF" text button from the first `Wrap` (or demote the filled button to CSV and keep the text buttons as the only PDF entry point).
- Result: exactly one control per export format, one primary CTA.

## Acceptance

- [ ] Phone 375px: heading text and primary button label are no longer identical, and only one control triggers `_exportPDF`
- [ ] Desktop 1200px+: same single primary action, no duplicated labels in the card
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules: reuse existing l10n keys or add ARB entries)
