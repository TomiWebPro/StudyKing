# Error-path widgets use `!` for localization (error screen can crash)

Status: claimed by sk-fixer-5h at 2026-12-13T23:28:22Z
## Severity
Critical for `ErrorRetryWidget` (crash loop); major for `NotFoundScreen`; minor for the rest. One-line fixes.

## Audit source
Read-only code audit, i18n (Dec 2026). Reference-safe implementations already in-repo: `error_boundary.dart:95`, `dialog_utils.dart:13`, `loading_indicator.dart:22`, `SplashScreen`, `LoadingScreen`.

## Affected area
- `lib/core/widgets/error_retry_widget.dart:27` — `final l10n = AppLocalizations.of(context)!;`. This widget **is** the error UI (used in `collapsible_card.dart:62-75` error branches). If localization is ever unavailable, the error screen itself throws during build → crash loop with no recovery.
- `lib/core/widgets/not_found_screen.dart:13` — same `!`. Renders on unknown/invalid routes — the path most likely to execute outside a fully localized subtree; a missing delegate turns "page not found" into a red screen.
- `lib/core/widgets/screen_app_bar.dart:84` — `tooltip: AppLocalizations.of(context)!.moreOptions`. App bars wrap every screen including splash/error states.
- `lib/features/teaching/presentation/widgets/chat_bubble.dart:285` — `} catch (e) { … final l10n = AppLocalizations.of(context)!; … }`: the error handler for failed evaluation rendering itself throws if l10n is missing.
- `lib/features/mentor/presentation/mentor_screen.dart:509,1134` (also direct `!` at `:459,:1304,:1628`) — `SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred))` inside `catch` (guarded by `mounted`, not by localization availability). Throwing inside an error handler masks the original failure.
- `lib/core/services/prerequisite_check_service.dart:97` — `showPrerequisiteDialog` static helper callable from any route; should follow the `dialog_utils` null-safe pattern. (File is outside presentation scope; flagged because callers are presentation.)

## How to resolve
Apply the house pattern everywhere: nullable read + English fallback.
- `error_retry_widget.dart`: `final l10n = AppLocalizations.of(context);` then `title ?? l10n?.somethingWentWrong ?? 'Something went wrong'`, `retryLabel ?? l10n?.retry ?? 'Retry'`.
- `not_found_screen.dart`: `l10n?.pageNotFound ?? 'Page not found'`, `l10n?.goToDashboard ?? 'Go to Dashboard'`, etc.
- `screen_app_bar.dart:84`: `AppLocalizations.of(context)?.moreOptions ?? 'More options'`.
- `chat_bubble.dart:285`: `AppLocalizations.of(context)?.unableToDisplayEvaluation ?? 'Unable to display evaluation'`.
- `mentor_screen.dart`: capture `l10n` before the `try`, or `?.errorOccurred ?? 'An error occurred'`.
- `prerequisite_check_service.dart:97`: nullable read + `??` fallbacks.

## Acceptance criteria
- [ ] No `AppLocalizations.of(context)!` remains on error/startup/dialog paths (grep-verified).
- [ ] Widget tests rendering each error path without localization delegates still pass (add where missing).
- [ ] `flutter analyze` clean on touched files.

## Related findings
`dropdown-value-sanitization-family` (profile/settings screens overlap), `mermaid-chart-hardcoded-english`.
