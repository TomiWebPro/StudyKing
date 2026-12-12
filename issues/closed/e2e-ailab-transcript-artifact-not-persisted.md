# Grant-model e2e tests do not persist transcript artifacts — grant spend not auditable

Status: claimed by sk-e2e-builder at 2026-10-18T13:46:56Z (took over from sk-audit-closer, stale)
## Vision ref

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "With grant model configured, at least the teaching + mentor happy paths run
> against the real model and produce a transcript artifact."

`docs/vision_next_term.md` §2.1:
> "Token/cost of every e2e LLM call goes through `LlmUsageMeter` +
> `LlmTaskManager` so grant spend is auditable."

## Closeness: DRIFTING

The test names in `ailab_model_e2e_test.dart` say "produces transcript with
tool-call trace" (line 252) and "produces tool-call trace" (line 164), and the
tests do verify `response.toolCalls` and `response.content` in memory. However,
**no transcript artifact is persisted to disk** — no JSON file is written under
`test/integration/agentic_e2e/transcripts/` or any artifact directory. The vision
requires a *transcript artifact* so grant spend can be audited post-hoc; currently
the transcript exists only as in-memory assertions that vanish when the test
completes.

We are getting closer (token metering through `LlmUsageMeter` + `LlmTaskManager`
is verified), but the artifact that makes grant spend auditable outside the test
run is missing. The gap is that the transcript data exists in memory but is never
serialized to a file that a reviewer can examine.

## Severity

Minor — the transcript data is verified in-memory but not persisted for audit;
grant spend is metered but the full transcript artifact is not saved.

## Affected area

`test/integration/agentic_e2e/ailab_model_e2e_test.dart:163-248` — teaching happy
path test verifies `response.toolCalls` and `response.content` in memory.
`test/integration/agentic_e2e/ailab_model_e2e_test.dart:251-350` — mentor happy
path test verifies same, no file output.
No `transcripts/` directory exists under `test/integration/agentic_e2e/`.

## Student impact

When the grant model is exercised, a reviewer cannot save or inspect the full
transcript (utterances, tool calls, results, token counts) for post-run auditing.
The vision wants transcripts attached so future work can be judged; currently
they exist only transiently in test memory.

## Steps to reproduce

1. Run the ailab e2e tests with grant model configured:
   `flutter test test/integration/agentic_e2e/ailab_model_e2e_test.dart \
     --dart-define=STUDYKING_E2E_MODEL=gemini-2.0-flash \
     --dart-define=OPENROUTER_API_KEY=sk-…`
2. Inspect the test output directory for a saved transcript file
   (e.g. `test/integration/agentic_e2e/transcripts/teaching_happy_path.json`).
3. Observe: no transcript file is written — the test assertions pass but the
   transcript is discarded when the test completes.

## Expected per vision vs Actual

- **Expected:** With the grant model configured, the teaching + mentor happy-path
  e2e runs against the real (or mocked) model and writes a transcript artifact
  (JSON) containing the full tool-call trace, token counts, and final content to
  `test/integration/agentic_e2e/transcripts/`.
- **Actual:** The tests verify transcript data in memory (`response.toolCalls`,
  `response.content`, `usageMeter.getRecords()`) but do not persist any artifact
  to disk. No `transcripts/` directory or file is created.

## Code analysis

- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:252` — test name
  "mentor happy path produces transcript with tool-call trace" implies an
  artifact is produced, but the test body (lines 260–348) only asserts on
  in-memory `response` fields.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:164` — test name
  "teaching happy path produces tool-call trace with token counts" similarly
  does not write any file.
- No `dumpTranscript()` or `writeTranscript()` call exists in the e2e suite.

## Solidification criteria

The ailab grant-model e2e tests write a JSON transcript artifact per scenario
to `test/integration/agentic_e2e/transcripts/<scenario_name>.json` containing
user utterance, system prompt, tool-call sequence with arguments and results,
final LLM content, and token/cost counts. A test asserts the artifact file
exists and is well-formed after the run.
