# LLM failover caches the backup response under the primary model id

Status: claimed by studyking-fixer at 2026-10-13T06:30:30Z
**Severity:** major (stale/wrong answers served for up to the cache TTL; streaming also bakes control-flow text into cached content)
**Affected area:** LLM service — provider failover + response cache (`LlmService.chat` / `LlmService.chatStream`)
**Reported by:** inline finder pass

## Description

`LlmService` keeps a single shared `LlmResponseCache`. On a server-error
failover, the **inner** backup `LlmService` instance (constructed in
`_callWithFallback` / `_streamBackup`) already caches the backup response
under the **backup** model id — correctly. But the **outer** service then
caches the same fallback response again, under the **primary** `modelId`:

- Non-streaming: `chat()` caches `result.data!` under the primary `modelId`
  whenever `_callWithFallback` returns success — including success produced
  by the backup provider.
- Streaming: the `StreamTransformer` in `chatStream()` caches `fullContent`
  under the primary `modelId` in `handleDone`. On failover, `fullContent`
  also contains the `'\n\n[Primary provider failed. Trying backup
  provider...]\n\n'` control notice yielded by `_streamWithFallback`, so
  the notice text is permanently baked into the cached entry.

Consequences:

1. **Wrong attribution / stale answers.** The primary model's cache entry
   now holds the backup model's answer. If the primary provider recovers,
   identical requests are still served the backup's stale answer from the
   primary model's cache entry until the TTL expires (default 10 minutes).
2. **Content pollution (streaming only).** Every cache hit on a
   failover-polluted entry yields the `[Primary provider failed...]`
   notice as if it were model output, as a single chunk.

## Steps to reproduce

1. Configure a primary provider (e.g. openRouter) and a backup provider
   (e.g. openAI) with a distinct `backupModel`, and a shared
   `LlmResponseCache`.
2. Make the primary call fail with HTTP 500 and the backup call succeed.
3. Call `chat(message: 'Hi', modelId: 'primary-model')` (or
   `chatStream(...)`) twice with the same arguments.

Observed (unit-test repro against `master`):

- Non-streaming: second call logs `Cache hit for feature=general,
  model=primary-model` and returns `Backup response` with **no** HTTP
  request (`httpCalls` stays 2).
- Streaming: second call logs `Cache hit (stream) ... model=primary-model`
  and emits a single chunk equal to
  `'\n\n[Primary provider failed. Trying backup provider...]\n\nBackup stream'`
  with no HTTP request.

## Expected behavior

A fallback response is cached under the model that produced it (the backup
service already does this internally). The outer service must not write a
fallback response into the primary model's cache entry, and streaming must
never persist the failover notice into cached content.

## Code analysis

- `lib/core/services/llm/llm_chat_service.dart:378-381` — `chat()` caches
  any successful `_callWithFallback` result under the primary `modelId`;
  `_callWithFallback` (lines 264-321) returns the backup result directly,
  so the caller cannot tell primary success from fallback success.
- `lib/core/services/llm/llm_chat_service.dart:441-452` — `chatStream()`
  accumulates every yielded chunk (including the failover notice from
  `_streamWithFallback`, line 219) into `fullContent` and caches it under
  the primary `modelId` in `handleDone`.
- `lib/core/services/llm/llm_chat_service.dart:248-262` / `:302-318` —
  the backup `LlmService` receives `cache: _cache` (the same cache), so
  its own `chat`/`chatStream` already persists the backup response under
  the backup model id.

## Suggested approach

Report fallback usage from `_callWithFallback` / `_streamWithFallback`
(e.g. an optional `void Function()? onFallback` callback invoked in the
failover branch) and skip the outer `_cache?.set(...)` when the response
came from the backup provider. The backup service's internal cache entry
under the backup model id remains the correct one.

Add regression tests in
`test/core/services/llm/llm_chat_service_test.dart` (both the
`backup provider fallback` and `backup provider fallback in chatStream`
groups) that fail a primary call with HTTP 500, succeed on the backup,
then repeat the call and assert another HTTP round-trip happens (i.e. no
cache hit under the primary model id) and — for streaming — that the
second stream emits the notice and the backup content as separate chunks.
