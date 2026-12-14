# API keys baked into binaries, sent over `http`, and copied through providers/memory

Status: claimed by codex-sk at 2026-12-13T02:58:42Z
## Severity
Major — key extraction via binary, network observer, or memory inspection.

## Audit source
Read-only security audit (Dec 2026).

## Affected area
- `lib/core/constants/app_api_config.dart:31-46,57-67` — `final openRouter = const String.fromEnvironment('OPENROUTER_API_KEY');` (comment says "inject via platform channels (keystore/native layer)" but the code bakes the define into the binary).
- `lib/features/settings/presentation/api_config_screen.dart:332-340,325-352` — base URL accepted without scheme check (`...replaceFirst(RegExp(r'/+$'), '')`); `Authorization: Bearer <key>` sent to it; "Test connection" POSTs the typed-in key to whatever URL is in the field.
- `lib/core/services/llm/llm_chat_service.dart:20-46`, `lib/core/providers/llm_providers.dart:41,68-88`, `api_config_screen.dart:239-267` — `LlmConfiguration` carries raw keys with no redaction; `backupApiKeyProvider` + `apiKeyProvider` hold plaintext in Riverpod state; keys copied into logging-adjacent objects.

## Description
1. Anyone with the APK/IPA extracts baked-in `--dart-define` keys with `strings`; rotation requires a rebuild; dev keys leak into release artifacts.
2. A typo'd or pasted `http://` endpoint sends the bearer key unencrypted; a network observer steals it. (Network defaults are otherwise sane: OpenRouter/YouTube/OpenAI are `https`; `http://localhost:11434` is Ollama-loopback only.)
3. "Test connection" exfiltrates the key to a malicious endpoint (docs/chat/phishing paste) with one button tap.
4. Keys live in provider state and in-memory copies, widening the blast radius of any info-disclosure bug.

## How to resolve
1. Runtime-only keys: secure storage / OS keystore via platform channel, user-entered in Settings; never bake production keys with `--dart-define`; document defines as local-dev-only.
2. Enforce `https://` for all non-Ollama providers (allow `http` only for `localhost`/RFC-1918 Ollama with an explicit warning); validate in UI + `LlmService._baseUrl`.
3. "Test connection": show the full endpoint + scheme warning before testing; never auto-retest on URL change.
4. Keep keys only in `SecureApiKeyService`; pass short-lived copies to the HTTP layer; override `toString()` to redact; clear controllers after save.

## Acceptance criteria
- [ ] Release binary contains no key material; `http` non-loopback endpoints rejected with a clear message.
- [ ] Tests for scheme enforcement + redacted `toString`; full `flutter test` passes.

## Related findings
`hive-unencrypted-and-keys-in-plaintext`, `backup-export-pii-and-plaintext`.
