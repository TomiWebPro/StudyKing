# Mermaid chart widgets hardcode English strings (empty states + titles)

Status: open

## Severity
Major — the only user-facing English hardcodes on normal (non-error) render paths. (Audit verified clean elsewhere: zero `toStringAsFixed` in presentation/utils/widgets, CSV-invariant/PDF-localized conventions hold, no cached l10n, arb key coverage complete for sampled important-screen keys in both `app_en.arb` and `app_es.arb`.)

## Audit source
Read-only code audit, i18n (Dec 2026).

## Affected area
`lib/core/widgets/mermaid_diagram.dart`:
- `:221,356,436` — `body: Text('No data', style: theme.textTheme.bodySmall)` in `_PieRenderer`, `_BarRenderer`, `_TableRenderer`. Spanish users see "No data" instead of e.g. "Sin datos". Notably `_TableRenderer:442` already does `AppLocalizations.of(context)?.chartData ?? 'Table'` correctly two lines below one violation.
- `:220,250,355,397,435` — `title: spec.title ?? 'Pie Chart'`, `?? 'Chart'`, `title: 'Table'`. The arb already contains `pieChart` ("Pie Chart") and `barChart` ("Bar Chart") keys (`app_en.arb:1400,1408`) — simply unused here.

## How to resolve
1. Add a `noData` key to both `.arb` files; use `AppLocalizations.of(context)?.noData ?? 'No data'` (same nullable pattern as line 442).
2. Resolve fallback titles via l10n reusing existing keys: `spec.title ?? l10n?.pieChart ?? 'Pie Chart'` (add a generic `chart`/`tableChart` key for the others).
3. Regenerate localizations (`flutter gen-l10n`) and add/extend a widget test rendering the empty states in `es`.

## Acceptance criteria
- [ ] Empty-state and fallback titles render localized in `en` + `es` (golden/widget test).
- [ ] `flutter gen-l10n` clean; full `flutter test` passes.

## Related findings
`error-widgets-l10n-bang-crash-loop`, `locale-number-grouping-plurals-time-labels`.
