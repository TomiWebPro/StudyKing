# Dev key placeholder in script + verbose logs leak paths/IDs (debugPrint in release)

Status: open

## Severity
Minor — hygiene; raises the cost of the major key/PII issues, not a hole alone.

## Audit source
Read-only security audit (Dec 2026). (Positive controls verified: `.env` gitignored and untracked — only `.env.example` with empty values; no `_logger.*(…apiKey…)` interpolation; no key-bearing `toString` — `_ProviderHttpError.toString()` returns only the sanitized message (`llm_chat_service.dart:152`); cache keys use `sha256(apiKey)` (`llm_chat_service.dart:884`); error UI is generic (`error_boundary.dart:110-122`); LLM status mapping hides bodies; `ALLOW_UNAUTHENTICATED_MODE` cannot leak into release (`security_config.dart:14-21,58-67`); no Crashlytics/Sentry sinks, `PlatformDispatcher.onError` only local-logs (`main.dart:162-165`).)

## Affected area
- `scripts/run_full_coverage.sh:25` — contains a real-looking `STUDYKING_ENCRYPTION_KEY` value (placeholder-shaped but key-format). Developers copy-paste it as a real key across environments, defeating per-environment secrecy.
- `lib/core/utils/logger.dart:15-30,45-50` — `debugPrint(output)`; `shouldLog()` returns true for info/warn/error always.
- `lib/core/utils/question_export_utils.dart:63,78`, `lib/core/services/progress_export_service.dart:55,428` — logs file paths and `studentId`s (`_logger.i('Exported …: ${file.path}')`, `_logger.w('getOverallStats failed for $studentId: …')`). Device logs (and pasted bug reports) accumulate identifiers and storage paths that aid targeted theft.

## How to resolve
1. Replace the script value with a generator/placeholder (`$(openssl rand -hex 32)` or `<set-locally>`); ensure the script never echoes the value; rotate any key ever used from that string.
2. Gate `info`/`debug` behind `kDebugMode`/verbose flag; scrub IDs/paths from messages (log counts/hashes); document "don't paste logs with IDs" in bug templates.

## Acceptance criteria
- [ ] No key-shaped values in scripts; release logs contain no IDs/paths (spot-check logcat output).
- [ ] Full `flutter test` passes.

## Related findings
`hive-unencrypted-and-keys-in-plaintext` (log hygiene matters more once data is encrypted — don't leak the map to the vault).
