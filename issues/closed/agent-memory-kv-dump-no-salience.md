# Agent Memory Is Key-Value Dumps, No Salience or Forgetting

**Severity:** major
**Affected area:** Core — Mentor Long-Term Memory / Personalization
**Reported by:** codebase audit

## Description

"Deeply understand student" memory is Hive key-value puts plus whole-profile
+ last-5-summaries prompt dumps. No embeddings, salience, consolidation, or
forgetting; session lists break on commas.

## Steps to reproduce

1. Store facts/sessions with commas; recall splits them incorrectly.
2. Grow history; observe prompt bloat (full profile + 5 raw summaries).

## Expected behavior

Episodic/semantic memory: salience-scored facts, embedding retrieval,
consolidation hierarchy, forgetting/pruning, compact context builder.

## Actual behavior

- `rememberFact/recallFact`: `agent_fact_${studentId}_$key` put/get.
- Sessions: `join(',')` / `split(',')`.
- `buildMemoryContext()` dumps profile + summaries + pending actions.

## Code analysis

- `lib/core/services/llm_agent/agent_memory.dart:41-49,62,78` — KV + comma lists (105 lines).
- `lib/core/services/long_term_memory.dart:176-212` — prompt dump (217 lines).
- `lib/core/services/conversation_memory.dart:16,26` — `maxTurns 20`, threshold 0.8 (docs claim 30).

## Suggested approach

1. Fix list encoding (JSON arrays, not comma-joined).
2. Add salience + embedding retrieval over facts/summaries; budgeted context builder.
3. Consolidation (session → weekly → durable traits) + TTL/forgetting.
4. Correct `docs/features/teaching.md:37` (20 vs 30 turns).
