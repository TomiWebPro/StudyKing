# Hive at rest is unencrypted and API keys persist in plaintext Hive (despite key ceremony)

Status: claimed by codex-sk at 2026-12-13T02:54:42Z
## Severity
Critical — anyone with file access reads all keys, profiles, and study data in cleartext.

## Audit source
Read-only security audit (Dec 2026). No real secret values are recorded here (redacted by the auditor).

## Affected area
- `lib/core/constants/security_config.dart:23-51,58-67` — `STUDYKING_ENCRYPTION_KEY` validated at startup (`encryptionKeyOrThrow`, length ≥ 32) but never used.
- `lib/core/data/hive_initializer.dart:39-73` — ~30 `openBox()` calls, none with `encryptionCipher`.
- `lib/features/settings/data/repositories/settings_repository.dart:46-63,204-245` — `await box.put('apiKey', key)` plaintext Hive write; `SettingsBox` round-trips `apiKey`/`backupApiKey`; `lib/main.dart:258-265` keeps Hive as fallback source (`_effectiveApiKey = secureKey.isNotEmpty ? secureKey : settings.apiKey`).
- Web: `Hive.initFlutter()` → IndexedDB with no cipher option anywhere (`hive_initializer.dart:39-73`); `llm_response_cache.dart:17,42` persists full prompts/responses; `main.dart:170`.

## Description
The startup key check is theater: the key is validated and then dropped on the floor — no box passes `encryptionCipher`, so everything (subjects, attempts, profiles, legacy `apiKey`/`apiKey_<service>` entries, LLM cache with full prompt/response content) sits in plaintext on disk / in IndexedDB. The "secure storage migration" does not remove the key from disk; legacy keys remain readable. On web the exposure additionally covers any XSS or shared-machine profile reader.

## How to resolve
1. Derive a `HiveAesCipher` from `STUDYKING_ENCRYPTION_KEY` in one helper (e.g. SHA-256 → 32 bytes, or PBKDF2; document the KDF choice) and pass `encryptionCipher:` to **every** `openBox()` (coordinate with the single-typed-opener issue — same call sites).
2. Stop writing keys to Hive entirely (secure storage only); one-time migration: copy to secure storage, then `delete()` all `apiKey*` entries from the Hive `settings` box.
3. Web: don't persist keys/prompts (memory-only + `flutter_secure_storage` web shim with a clear warning); minimize cached content; document that web storage is unencrypted.
4. Add a startup test asserting no `openBox` call lacks a cipher, and a test asserting `SettingsBox.toJson()`/Hive `settings` box contains no key material.
5. Document key rotation/migration (what happens when the key changes).

## Acceptance criteria
- [ ] At-rest data unreadable without the key (verified by inspecting box files); no `apiKey*` keys in Hive.
- [ ] New tests pass; full `flutter test` passes; `flutter analyze` clean.

## Related findings
`hive-boxes-opened-untyped-first` (same call sites), `backup-export-pii-and-plaintext`, `api-key-distribution-and-http-endpoints`.
