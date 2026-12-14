# Planner roadmap dialog leaks controllers; session history double-`!` on nullable model

Status: claimed by sk-fixer-5h at 2026-12-13T23:35:35Z
## Severity
Minor (leak, not crash; latent null-deref risk).

## Audit source
Read-only code audit, UI robustness (Dec 2026). (Audit also verified clean: `upload_screen` disposes all three controllers and removes the bulk-service listener (L90-97); `source_detail_screen` disposes search/scroll controllers; `question_bank_screen:868-874` correctly disposes in `finally`; bulk list `ListView` uses `shrinkWrap` + `NeverScrollableScrollPhysics` — no overflow risk; `focus_timer_screen:875` `firstWhere` is guarded by `.any` in the same expression and is safe.)

## Affected area
- `lib/features/planner/presentation/planner_screen.dart:82-106` — `goalController`/`daysController` created per `_showCreateRoadmapDialog` invocation; no `dispose()` on any exit path. Each dialog opening leaks two `TextEditingController`s + listeners until GC.
- `lib/features/sessions/presentation/session_history_screen.dart:646-649`:
  ```dart
  if (session.tutorMetadata?.totalTokensUsed != null && session.tutorMetadata!.totalTokensUsed > 0) …
  formatCompactNumber(session.tutorMetadata!.totalTokensUsed, …)
  ```
  Safe today only because `tutorMetadata` is a plain final field evaluated twice in one build; any future getter/computed override (or concurrent mutation of a non-final model) turns the second `!` into a null-deref. It also evaluates the getter three times.

## How to resolve
1. Wrap the `await showDialog…` in try/finally and dispose both controllers (or hoist them to State and dispose in `dispose()`); copy the `question_bank_screen:868-874` `finally` pattern already in-repo.
2. Hoist once: `final tokens = session.tutorMetadata?.totalTokensUsed; if (tokens != null && tokens > 0) …`.

## Acceptance criteria
- [ ] No undisposed controllers on the dialog path (review); `tokens` hoisted.
- [ ] Related widget tests pass; `flutter analyze` clean.

## Related findings
None — standalone cleanup.
