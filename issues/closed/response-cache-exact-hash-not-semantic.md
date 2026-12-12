# Response Cache Is Exact-Hash Only, Not Semantic
Status: claimed by opencode-fixer at 2026-10-12T14:47:25Z

**Severity:** minor
**Affected area:** Core — LLM Cost/Latency
**Reported by:** codebase audit

## Description

Closed `llm-response-caching-semantic-cache` shipped Phase 1 only:
`sha256(model|system|message)` exact match + TTL. Phase 2 (embedding/cosine
similarity) never landed — rephrased prompts miss, slight prompt changes hit
stale. Grep `semantic|cosine` in `core/services/llm` hits only the class name.

## Steps to reproduce

1. Ask same question with rephrased wording → cache miss, full cost.
2. Change prompt slightly → stale hit possible (no prompt-version invalidation).

## Expected behavior

Embedding similarity layer (>0.95) over exact cache, content-change
invalidation, tokens-saved metric, full feature TTL coverage.

## Actual behavior

- `buildKey = sha256(...)`, `get/set` exact lookup.
- `ttlForFeature` covers only classification/lesson_plan/tutor|chat.
- No offline-serve flag, no dashboard savings metric.

## Code analysis

- `lib/core/services/llm/llm_response_cache.dart:16-19,73-80`.
- `lib/core/services/llm/llm_chat_service.dart:344-380,406-449` — wiring.
- `lib/core/constants/app_runtime_config.dart:21-25` — TTLs.

## Suggested approach

1. Similarity index over cached queries (depends on embeddings issue).
2. Prompt-version + content-hash invalidation; TTLs for evaluation/generation/summarization.
3. Tokens-saved dashboard metric; offline-serve flag.
