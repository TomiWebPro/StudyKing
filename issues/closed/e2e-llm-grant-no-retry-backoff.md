# LLM transport has no retry-with-backoff for flaky grant-model calls — only failover to a backup provider

Status: claimed by sk-retry-fixer at 2026-10-18T04:52:04Z (took over from sk-e2e-retry-builder, stale)
## Vision ref

`docs/vision_next_term.md` §2.1 (What to build), harness rules:
> "Flaky-network resilient: retry with backoff, timeout per step,
> `CHECK: PASS/FAIL` style verdict per scenario."

## Closeness: DRIFTING

The `LlmService` transport layer implements B4 failover — when the primary
provider returns a 5xx, timeout, or `SocketException`, it switches to a backup
provider (`_streamWithFallback` at `llm_chat_service.dart:181`, `_callWithFallback`
at `llm_chat_service.dart:268`). However, there is **no retry-with-backoff** on
the same provider. A transient network blip (single dropped packet, momentary
503, brief DNS hiccup) immediately either:

- burns the backup-provider budget (if `config.hasBackup`), or
- fails the entire request outright (when no backup is configured, which is the
  common single-provider case for the ailab grant).

The vision explicitly requires "retry with backoff" as a flaky-network resilience
mechanism in its own right — distinct from (and cheaper than) failing over to a
different provider. Transient errors that would clear on a second attempt are
instead escalated to backup-failover or surfaced as hard failures, degrading
both grant-model budget utilisation and student experience during live lessons.

## Severity

Major — flaky 5xx / timeout responses during a live tutoring turn cause the
entire turn to fail or jump to the backup model unnecessarily, breaking the
agentic conversation flow and wasting grant compute on avoidable failovers.

## Affected area

`lib/core/services/llm/llm_chat_service.dart:181-234` — `_streamWithFallback`:
on `_isServerError` (lines 215-217: 500/502/503/timed out/ConnectionFailedError/
SocketException), the code calls `onFallback?.call()` and immediately streams to
the backup provider (line 222) or `rethrow` (line 231). There is no
retry loop, no backoff delay, no attempt count.

`lib/core/services/llm/llm_chat_service.dart:268-326` — `_callWithFallback`
(non-streaming path): identical pattern. On `isServerError` (lines 296-298), it
fails over or returns the failure result — no retry-with-backoff.

Grep across `lib/core/services/llm/` for `retry`, `backoff`, `Retry`, `Backoff`,
`exponential` returns **zero** matches, confirming no retry logic exists anywhere
in the transport.

## Student impact

A student asking the mentor or tutor a question during a live lesson may hit a
transient network error. Instead of a single quick retry (the standard fix for
flaky 5xx/timeouts), the request either:
1. Immediately escalates to the backup provider (consuming a more expensive
   grant-model call), or
2. Fails outright with "An error occurred during processing" if no backup is
   configured — a visible disruption during what should be a conversational
   interruption.

The ailab grant computes tokens spent; without retry-with-backoff, avoidable
failovers and hard failures both inflate real costs and reduce the number of
genuine student interactions the grant can validate.

## Steps to reproduce

1. Configure the grant model: `STUDYKING_E2E_MODEL` + `OPENROUTER_API_KEY` set.
2. Ensure a single provider (no backup) — the common grant-model case.
3. Simulate a transient 503 or `SocketException` on the primary provider's
   `/chat/completions` call during an e2e agentic run.
4. Observe: the `AgentLoop` (via `LlmService.chatStream` → `_streamWithFallback`)
   catches the error at line 213, determines it is a `_isServerError` at
   lines 215-217, finds `config.hasBackup == false` at line 219, and `rethrow`s
   at line 231.
5. The student-facing turn fails immediately — no retry was attempted.

## Expected per vision vs Actual

- **Expected:** When a transient server error or timeout is detected, retry the
  same provider with exponential backoff (e.g., 1s → 2s → 4s) up to a small
  attempt cap (e.g., 3) before falling over to the backup provider. A per-step
  timeout bounds each attempt. The e2e harness can flag transient errors that
  recover on retry with a `CHECK: PASS` verdict.
- **Actual:** The first transient error immediately triggers backup failover or
  a hard rethrow — no retry-with-backoff is attempted. A grep of the entire
  `lib/core/services/llm/` directory finds no retry or backoff logic.

## Code analysis

- `lib/core/services/llm/llm_chat_service.dart:181` — `_streamWithFallback`
  comment: "Attempt streaming with a backup provider if primary fails (B4)".
  The try/catch at lines 198-233 distinguishes only *failover*, not *retry*.
- `lib/core/services/llm/llm_chat_service.dart:215-217` — `_isServerError` flag
  classifies 500/502/503/timed out/ConnectionFailedError/SocketException as
  retry-worthy errors, but instead of retrying the primary, the code jumps to
  backup or rethrows.
- `lib/core/services/llm/llm_chat_service.dart:219` — `if (isServerError &&
  config.hasBackup)` — only branches to backup; no inner retry loop.
- `lib/core/services/llm/llm_chat_service.dart:230-231` — `else { rethrow; }`
  when no backup is configured — zero retries.
- `lib/core/services/llm/llm_chat_service.dart:268-326` — `_callWithFallback`
  (non-streaming): same absence; lines 294-324 fail over or return failure with
  no retry-with-backoff.
- `test/integration/agentic_e2e/agentic_e2e_test.dart` — no test asserts that a
  transient 5xx error is retried with backoff before failing over.

## Solidification criteria

When a transient server error or timeout is detected by `_streamWithFallback` /
`_callWithFallback`, the transport retries the primary provider with exponential
backoff (e.g., 1s → 2s → 4s, max 3 attempts) before falling over to the backup
provider. A per-step timeout bounds each attempt. An e2e test in
`test/integration/agentic_e2e/` injects a transient 503 / `SocketException`
(`MockClient` that fails the first N calls then succeeds) and asserts:

1. The request eventually succeeds via retry-with-backoff on the primary
   provider (not by burning the backup).
2. Backoff delays are non-zero (verifiable via a fake `clock` or
   `Stopwatch`-based assertion in the test).
3. After exhausting retries, the failover path still works for genuine
   persistent failures.
