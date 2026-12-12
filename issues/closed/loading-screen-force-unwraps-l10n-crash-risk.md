# LoadingScreen force-unwraps AppLocalizations.of(context)! — inconsistent with sibling loading widgets, latent crash
Status: claimed by opencode-agent at 2026-10-11T20:03:38Z

## Severity
Low-medium — `LoadingScreen` is a loading/startup widget that force-unwraps `AppLocalizations.of(context)!` for its semantics label, while the sibling loading widgets (`shimmer_widget`, `splash_screen`) use the safe `l10n?.key ?? fallback` pattern required by AGENTS.md. If `LoadingScreen` is ever built before localizations are guaranteed (early startup, a route transition, or a test harness without localizations), the `!` throws.

## Affected area
Core widgets — `lib/core/widgets/loading_screen.dart:21` (`LoadingScreen.build`); reference implementations `lib/core/widgets/shimmer_widget.dart:62-65` and `lib/core/widgets/splash_screen.dart:13,26,34`.

## Description
AGENTS.md (l10n Null-Coalesce Fallback Pattern) establishes that loading/startup widgets should use `l10n?.key ?? 'English fallback'` "to avoid crashes during early startup", and names `lib/core/widgets/shimmer_widget.dart` (loading semantics label) as a core file using the pattern. The codebase follows this for the two comparable widgets:

- `shimmer_widget.dart:62-65`: `final l10n = AppLocalizations.of(context); ... label: l10n?.loading ?? ''`
- `splash_screen.dart:13,26,34`: `final l10n = AppLocalizations.of(context); ... l10n?.appTitle ?? 'StudyKing' ... l10n?.tagline ?? 'AI-Native Learning Companion'`

`LoadingScreen` computes the same kind of loading semantics label but force-unwraps:

```dart
@override
Widget build(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;                 // line 21 — force-unwrap
  final effectiveLabel = semanticsLabel ?? message ?? l10n.loading;
  return LoadingIndicator(message: message, ..., semanticsLabel: effectiveLabel);
}
```

`LoadingScreen` is used in loading states across the app (`content_library_screen.dart:272`, `source_detail_screen.dart:266`, `profile_screen.dart:289`, `session_history_screen.dart:344`, `question_bank_screen.dart:1276`, `practice_screen.dart:1160`, `subject_detail_screen.dart:507`). In normal in-app use the context has localizations, so the `!` happens to hold — but it is the one loading widget that will crash if reused in a pre-localization context, and it diverges from the convention its siblings follow.

## Steps to reproduce
1. Build `LoadingScreen()` with a `BuildContext` that has no `AppLocalizations` ancestor (e.g., a bare `Scaffold` outside `MaterialApp` localizations, or a widget-test context without `localizationsDelegates`).
2. Observe: `AppLocalizations.of(context)!` throws `Null check operator used on a null value` instead of rendering the spinner with a fallback label.

**Expected vs Actual**

- **Expected:** `final l10n = AppLocalizations.of(context); ... ?? l10n?.loading ?? 'Loading'`, matching `shimmer_widget`/`splash_screen`, so the spinner renders with a fallback semantics label when l10n is unavailable.
- **Actual:** `AppLocalizations.of(context)!` throws when l10n is null.

## Code analysis
- `lib/core/widgets/loading_screen.dart:21` — `final l10n = AppLocalizations.of(context)!;` force-unwrap.
- `lib/core/widgets/loading_screen.dart:22` — `l10n.loading` read from the non-null l10n.
- `lib/core/widgets/shimmer_widget.dart:62-65` — reference implementation using `l10n?.loading ?? ''`.
- `lib/core/widgets/splash_screen.dart:13,26,34` — reference implementation using `l10n?.appTitle ?? 'StudyKing'` / `l10n?.tagline ?? '...'`.
- Callers (all in-app, hence why the `!` is not exercised today): `content_library_screen.dart:272`, `source_detail_screen.dart:266`, `profile_screen.dart:289`, `session_history_screen.dart:344`, `question_bank_screen.dart:1276`, `practice_screen.dart:1160`, `subject_detail_screen.dart:507`.

## Suggested approach
```dart
@override
Widget build(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  final effectiveLabel = semanticsLabel ?? message ?? l10n?.loading ?? 'Loading';
  return LoadingIndicator(message: message, strokeWidth: strokeWidth,
      color: color, semanticsLabel: effectiveLabel);
}
```
Add a widget test that pumps `LoadingScreen` without localizations and asserts it builds without throwing and exposes the fallback semantics label.
