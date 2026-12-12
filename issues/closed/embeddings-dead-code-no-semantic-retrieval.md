# Embeddings Service Dead Code, No Semantic Retrieval or RAG
Status: claimed by opencode-builder at 2026-10-12T15:51:09Z

**Severity:** major
**Affected area:** Core — Knowledge System / Question Search
**Reported by:** codebase audit

## Description

Vision promises structured knowledge + semantic retrieval, but
`LlmEmbeddingsService.embed()` has zero callers. No vector store, batching,
cosine search, or chunk index. `SearchQuestionsTool` is an O(N) substring
scan over `getAll()`.

## Steps to reproduce

1. Grep callers of `embed(` — none outside the service.
2. Ask mentor for conceptually related questions with different wording → missed.

## Expected behavior

Embedding-backed retrieval: chunk index over sources/questions, batched
embed, cosine top-k with filters, wired into search + semantic cache + memory.

## Actual behavior

- Single POST `$url/embeddings`, no batching/store/search.
- Search = `q.text.normalized.contains(lower)` + `.take(limit)`.

## Code analysis

- `lib/core/services/llm/llm_embeddings_service.dart:63-87` — single embed.
- `lib/features/mentor/services/tools/search_questions_tool.dart` — substring scan.

## Suggested approach

1. Add local vector store (Hive-backed) + batch embed + cosine top-k.
2. Index sources/questions/topics; wire search tool to hybrid lexical+semantic rank.
3. Reuse for semantic cache (Phase 2) and agent memory retrieval.
4. Benchmarks + recall tests on paraphrase queries.
