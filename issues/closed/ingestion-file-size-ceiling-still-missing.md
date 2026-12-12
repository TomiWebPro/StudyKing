# No device-aware file-size or token ceiling for PDF ingestion

Status: claimed by visionary at 2026-10-20T17:53:08Z
## Vision ref

`agent_must_read.md` §11 (content ingestion):
> "Students should be able to upload large amounts of study materials such as textbooks, PDFs, notes, question banks, syllabi."

`docs/vision_next_term.md` §4.3 (CPU/system monitoring + prep tools):
> "Prep scheduler respects it: heavy jobs yield/defer, light jobs proceed."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap → context-enrichment issue)."

Dry-run-test scenario `scenario_offline_low_end_device_stress.md` Step 5 (FAIL):
> "The system should warn about large files on constrained devices and offer chunked/queued ingestion."

## Closeness: MISSING

The `ingestion-file-size-token-ceiling-missing.md` issue (closed) tracked this gap but was closed without resolving it. The system has no device-aware file-size ceiling for PDF ingestion. `IngestPdfToKbTool` (`ingest_pdf_to_kb_tool.dart:9`) is registered and traced through `AgentLoop`, but it does not check file size against device constraints (battery, memory, CPU load) — it proceeds to parse regardless, potentially crashing or draining battery on low-end devices.

## Severity

Minor — large PDF uploads on low-end devices may fail or drain battery without warning; no graceful degradation.

## Affected area

- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:9` — no file-size ceiling check.
- `lib/core/services/system_monitor_service.dart:20` — `SystemMonitorService.canRunHeavyPrepNow` exists but is not consulted by the ingestion tool.
- `lib/core/services/llm_agent/idle_executor.dart:43` — defers heavy tasks but ingestion is invoked directly during conversation, not via the idle queue.

## Student impact

A student on a low-end phone with 15% battery tries to upload a large PDF textbook. The system starts parsing immediately without checking file size or device constraints, potentially crashing or draining the battery. There is no warning about large files on constrained devices.

## Steps to reproduce

1. Student is on a low-end device with 15% battery.
2. Upload a large PDF (e.g. 200+ pages).
3. Observe: `IngestPdfToKbTool` proceeds to parse without checking file size or device constraints.

## Expected per vision vs Actual

- **Expected:** Before parsing, the ingestion tool checks file size against a device-aware ceiling and offers chunked/queued ingestion on constrained devices.
- **Actual:** `ingest_pdf_to_kb_tool.dart:9` has no file-size ceiling check; no device constraints are consulted during ingestion.

## Code analysis (file:line)

- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:9` — no size check.
- `lib/core/services/system_monitor_service.dart:20-55` — `canRunHeavyPrepNow` exists but is not called by the ingestion tool.
- `lib/core/services/llm_agent/idle_executor.dart:240-255` — defers heavy tasks but ingestion is invoked directly during conversation.

## Solidification criteria

`IngestPdfToKbTool` checks file size against a device-aware ceiling before parsing and offers chunked/queued ingestion on constrained devices. A unit test verifies the tool rejects or queues large files when `SystemMonitorService.canRunHeavyPrepNow` is false.
