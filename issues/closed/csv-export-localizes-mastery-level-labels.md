# `exportComprehensiveCSV` localizes the Mastery Level column (CSV must stay invariant `en`)
Status: claimed by ling-agent at 2026-10-11T15:56:58Z

## Severity
Minor — i18n convention violation; CSV data becomes locale-dependent

## Affected area
Core export — `lib/core/services/progress_export_service.dart`
(`exportComprehensiveCSV`, `_masteryLevelLabel`); caller
`lib/features/dashboard/presentation/widgets/export_section.dart:193`

## Description
AGENTS.md (i18n / Number Formatting Conventions): *"**CSV exports** should
remain in invariant `en` format (CSV is data, not display)."*

`ProgressExportService.exportComprehensiveCSV` renders the "Mastery Level" CSV
column through `_masteryLevelLabel(ms.masteryLevel, l10n)`, which returns the
**localized** label via `AppLocalizations`:

```dart
String _masteryLevelLabel(MasteryLevel level, AppLocalizations? l10n) {
  return switch (level) {
    MasteryLevel.novice => l10n?.masteryLevelNovice ?? 'Novice',
    MasteryLevel.browsing => l10n?.masteryLevelBrowsing ?? 'Browsing',
    MasteryLevel.developing => l10n?.masteryLevelDeveloping ?? 'Developing',
    MasteryLevel.proficient => l10n?.masteryLevelProficient ?? 'Proficient',
    MasteryLevel.expert => l10n?.masteryLevelExpert ?? 'Expert',
  };
}
```

The dashboard export passes the live `AppLocalizations`
(`export_section.dart:193`: `await exportService.exportComprehensiveCSV(studentId, l10n: l10n)`),
so for an `es`-locale user the CSV's `Mastery Level` column contains
`Novato`, `Explorando`, `En desarrollo`, … instead of the invariant English
values (verified: `app_es.arb:1946` `"masteryLevelNovice": "Novato"`).

The same file's other export paths follow the convention correctly:
`exportComprehensivePDF` (line 180) is user-facing and correctly uses the
user's locale; `sessionsToCSV` in `session_export_service.dart` correctly
keeps everything invariant. Only the CSV mastery-level column is localized.

## Steps to reproduce
1. Set the app language to Español (Profile → language), or call
   `exportComprehensiveCSV(studentId, l10n: AppLocalizations.of(context))`
   with an `es` `AppLocalizations`.
2. Trigger the comprehensive CSV export from the Dashboard export section.
3. Open the exported file and inspect the `=== Topic Mastery ===` section.

**Expected vs Actual**

- **Expected:** the CSV `Mastery Level` column contains invariant English
  values (`Novice`/`Browsing`/`Developing`/`Proficient`/`Expert`) regardless
  of the user's locale, per the AGENTS.md CSV-invariant rule.
- **Actual:** the column contains localized values (`Novato`, …) for non-`en`
  users, making the CSV content locale-dependent (breaks downstream
  parsing/diffing of exported data).

## Code analysis
- `lib/core/services/progress_export_service.dart:137` — the CSV row writes
  `'$level'` where `$level` comes from the localized helper.
- `lib/core/services/progress_export_service.dart:132` —
  `final level = _masteryLevelLabel(ms.masteryLevel, l10n);`
- `lib/core/services/progress_export_service.dart:171-178` —
  `_masteryLevelLabel` returns `l10n?.masteryLevelX ?? 'English'` (localized
  when `l10n` is provided).
- `lib/core/services/progress_export_service.dart:90-92` —
  `exportComprehensiveCSV(String studentId, {AppLocalizations? l10n})` accepts
  the localizations object, enabling the violation.
- `lib/features/dashboard/presentation/widgets/export_section.dart:193` —
  caller passes `l10n: l10n`, so real exports are localized.
- `lib/l10n/app_es.arb:1946` — `"masteryLevelNovice": "Novato"` confirms the
  localized value differs from the English invariant.

## Suggested approach
Keep `_masteryLevelLabel` for the PDF path (user-facing, locale-correct), but
have `exportComprehensiveCSV` use the invariant English labels — either a
separate `_masteryLevelLabelEn(MasteryLevel)` helper, or call
`_masteryLevelLabel(ms.masteryLevel, null)` (the existing `?? 'English'`
fallback already yields the invariant values) for the CSV rows. Add a unit test
asserting the CSV contains `Novice`/`Proficient` etc. even when an `es`
`AppLocalizations` is passed.
