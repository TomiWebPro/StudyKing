# formatCurrency leaves trailing zeros for locales where the currency symbol follows the number (de/es/fr/it → "1,5000 EUR" instead of "1,50 EUR")

## Severity
Medium — user-facing cost displays show wrong precision in most European locales; violates the AGENTS.md locale-aware number formatting convention

## Affected area
Core utils — `lib/core/utils/number_format_utils.dart` (`formatCurrency`); call sites `lib/features/settings/presentation/settings_screen.dart:385,1646`, `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:355`

## Description
`formatCurrency` renders with `maxFractionDigits` and then strips trailing zeros down to `minFractionDigits` by splitting the formatted string on the locale's decimal separator:

```dart
final separator = NumberFormat.decimalPattern(localeName).format(0.1).substring(1, 2);
final parts = result.split(separator);
if (parts.length == 2) {
  var fraction = parts[1];
  while (fraction.length > minFractionDigits && fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return '${parts[0]}$separator$fraction';
}
```

For locales whose `NumberFormat.currency` pattern places the currency name/symbol **after** the number (e.g. `de`, `es`, `fr`, `it`: `"1,5000 EUR"`), the split yields `["1", "5000 EUR"]`. The trailing-zero loop checks `fraction.endsWith('0')`, but the fraction part ends with the currency suffix (`"EUR"`), so no zeros are ever stripped. The result keeps all `maxFractionDigits` zeros.

Verified by running the helper with the project's `intl`:

```
en_US: USD1.50        # correct (symbol prefixes, fraction="50" → stripped)
de:    1,5000 EUR     # BUG: expected "1,50 EUR"
es:    1,5000 EUR     # BUG
fr:    1,5000 EUR     # BUG
it:    1,5000 EUR     # BUG
```

The bug only triggers when `minFractionDigits < maxFractionDigits` (the stripping branch). Affected production call sites:
- `settings_screen.dart:385` — `formatCurrency(getTotalCost(), l10n.localeName)` (defaults 2/4)
- `settings_screen.dart:1646` — `formatCurrency(totalCost, l10n.localeName)` (defaults 2/4)
- `llm_task_manager_screen.dart:355` — `formatCurrency(task.estimatedCost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 4)`

So in any comma-decimal, suffix-currency locale, the Settings "Total cost" row and the LLM task manager's per-task estimated cost render with four fraction digits (e.g. "0,0123 USD" / "0,0123 EUR" for a sub-cent cost, "1,5000 EUR" for $1.50) instead of the intended two.

## Steps to reproduce
1. Set the app language to German/Spanish/French/Italian (Profile → language).
2. Open Settings → the LLM "Total cost" row (`settings_screen.dart:385`), or the usage summary (`settings_screen.dart:1646`), or the LLM task manager per-task cost (`llm_task_manager_screen.dart:355`).
3. Observe the cost string for any value with trailing zeros in the 3rd/4th decimal place (e.g. a cost of 1.5).

**Expected vs Actual**

- **Expected:** `1,50 EUR` (two fraction digits, locale-formatted).
- **Actual:** `1,5000 EUR` (four fraction digits; trailing zeros never stripped because the fraction part contains the currency suffix).

## Code analysis
- `lib/core/utils/number_format_utils.dart:52-80` — `formatCurrency`; the trailing-zero stripping at lines 65-78 splits on the decimal separator and strips `fraction.endsWith('0')`, which fails whenever the currency suffix is part of `parts[1]`.
- `lib/features/settings/presentation/settings_screen.dart:385` — default-arg call (2/4) on the total-cost ListTile subtitle.
- `lib/features/settings/presentation/settings_screen.dart:1646` — default-arg call (2/4) in the usage summary.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:355` — explicit `minFractionDigits: 2, maxFractionDigits: 4` per-task cost.
- AGENTS.md "i18n / Number Formatting Conventions": user-facing numeric displays must use the locale-aware helpers — the helper itself is defective for suffix-currency locales.

## Suggested approach
Strip trailing zeros on the *numeric* portion only, not the whole formatted string. Options:
1. Format the absolute value with `NumberFormat` (no currency symbol) using `decimalDigits: maxFractionDigits`, strip zeros, then re-attach the currency via a simple pattern/`NumberFormat.simpleCurrency` — or
2. Build the fraction string by formatting `value` (not the currency-formatted result) with a decimal pattern, strip zeros, and combine with the currency symbol/name obtained from `NumberFormat.currency`'s symbol/name for the locale.

Simplest robust fix: format with `NumberFormat.currency(locale: localeName, symbol: symbol, decimalDigits: maxFractionDigits)`, then locate the decimal separator index and strip zeros only from the digit run immediately following it (stop at the first non-digit character), instead of splitting the entire string into two parts. Add unit tests for `en_US`, `de`, `es`, `fr`, `it` asserting `formatCurrency(1.5, locale)` ends with the two-digit form ("1.50", "1,50") and never contains four fraction digits.
