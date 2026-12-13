# Small hygiene bundle: `.normalized` bypass, non-`const` logger, fire-and-forget futures

Status: open

## Severity
Minor — no crash; consistency and future-proofing.

## Audit source
Read-only code audit, error handling (Dec 2026). (Audit also verified clean: no empty `catch (_) {}` in `lib/`, no inline `const Logger(...).e(...)`, `.normalized` used in ~100 sites, the single `.e()` in `main.dart:163` is the legitimate use case, and `throw` in private helpers/startup config is allowed and widely correct.)

## Affected area
- `lib/core/utils/mermaid_diagram... ` — actually `lib/core/utils/mermaid_parser.dart:225,352`: `line.trim().toLowerCase()` / `final t = line.trim().toLowerCase()` instead of the `.normalized` extension (`lib/core/utils/string_extensions.dart:2`). Bypassing it means future normalization changes (e.g. Unicode folding) won't apply to the diagram parser.
- `lib/features/planner/presentation/widgets/multi_syllabus_input.dart:48`: `static final _logger = Logger('MultiSyllabusInput');` — missing `const` (convention: `static final Logger _logger = const Logger('Name')`). (Note: the `mastery_remaining_lessons_estimator.dart:71-72` grep hit is a false positive — it *is* `const`, split across two lines.)
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:222-224`: `_onSessionComplete` fires `_loadStats()` (unawaited), `_recordAdherence(session)`, `_checkBadges(session)` without awaiting. `_loadStats` self-logs, but callers can't react; the other two aren't even `unawaited`-marked, so a future refactor removing their internal `try/catch` creates unhandled async errors. (Related lower-risk instances in `llm_response_cache.dart:56,72,89,97` and `conversation_manager.dart:344,490,616` are correctly contained but should add `.ignore()`/error callbacks for clarity.)

## How to resolve
1. `mermaid_parser.dart`: `line.normalized` / `final t = line.normalized;` (add the extension import if missing).
2. `multi_syllabus_input.dart:48`: `static final Logger _logger = const Logger('MultiSyllabusInput');`.
3. `focus_timer_screen.dart`: `await` all three in a `Future.wait` with per-future `Result` checks, or at minimum mark all three `unawaited` and document that callee-internal logging is the error sink.

## Acceptance criteria
- [ ] `flutter analyze` clean on all touched files; related widget tests pass.

## Related findings
None — standalone cleanup.
