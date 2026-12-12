# Grant-model e2e tests always use MockClient — never run real prompts against the ailab grant model

Status: claimed by e2e-closer at 2026-10-18T10:50:32Z (took over from e2e-agentic-fixer, stale)
## Vision ref

`docs/vision_next_term.md` §2.1 (What to build):
> "LLM-backed mode (opt-in via env, e.g. `STUDYKING_E2E_MODEL`, default off in
> CI): runs real prompts against the ailab grant model; records transcripts,
> tool-call traces, token counts."

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "With grant model configured, at least the teaching + mentor happy paths run
> against the real model and produce a transcript artifact."

## Closeness: DRIFTING

The e2e test infrastructure is scaffolded and the env-var gate exists
(`grantModelConfigured` at `ailab_model_e2e_test.dart:58`), but
`buildGrantLlmService` — used by every test in the suite — **always** injects a
`MockClient` (line 78) regardless of whether `STUDYKING_E2E_MODEL` and
`OPENROUTER_API_KEY` are present. The comment at lines 70–72 admits this
explicitly: "the mock HTTP client ensures no real API calls are made."

When the env vars ARE configured, only the model ID and API key fields in
`LlmConfiguration` change — the underlying `httpClient` is still the mock that
returns canned `scriptedResponses`. The AgentLoop runs against scripted strings,
not real LLM reasoning. The vision says grant spend should exercise real prompt
quality and failure modes; currently it is spent on nothing real.

We are getting closer (the harness, env gate, token metering, and transcript
artifacts are all wired), but the core contract — "runs real prompts against the
grant model" — is not fulfilled.

## Severity

Major — the ailab grant's entire purpose is to validate real agentic behaviour
against a real model. With MockClient hardcoded, grant compute is never actually
exercised, making the metering and transcript artifacts meaningless artifacts of
a mock path.

## Affected area

`test/integration/agentic_e2e/ailab_model_e2e_test.dart:73-114` —
`buildGrantLlmService` unconditionally assigns `MockClient` to `http.Client`
(line 78), ignoring `grantModelConfigured` and never falling through to a real
`http.Client`.
`test/integration/agentic_e2e/ailab_model_e2e_test.dart:164-248` — teaching
happy path test calls `buildGrantLlmService` (mock); even with env vars present
the LLM responses are `scriptedResponses`, not model-generated.
`test/integration/agentic_e2e/ailab_model_e2e_test.dart:250-348` — mentor happy
path test: same issue.
`test/integration/agentic_e2e/ailab_model_e2e_test.dart:351-411` — the mock-path
metering test comment (line 355) reads: "This test ALWAYS runs (even without env
vars) by using a MockClient."

## Student impact

The ailab grant is paid compute intended to validate that the agent loop
thinks→acts→observes correctly against a real model. Today, no real prompt ever
reaches the grant model — every "granted" run is answered by a local mock.
Reviewers cannot tell whether prompt quality, tool-selection, or failure-mode
handling works in production until a real student hits the issue.

## Steps to reproduce

1. Configure the grant model:
   `flutter test test/integration/agentic_e2e/ailab_model_e2e_test.dart \
     --dart-define=STUDYKING_E2E_MODEL=gemini-2.0-flash \
     --dart-define=OPENROUTER_API_KEY=sk-...`
2. Inside any test, set a breakpoint or log at `llm_chat_service.dart:568`
   (the real `httpClient.post` call).
3. Run the "teaching happy path" test.
4. Observe: the breakpoint is never hit — the `MockClient` interceptor (line 78)
   short-circuits before any real HTTP request is made.
5. The `scriptedResponses` list (e.g. line 175) drives every answer; the real
   model is never consulted.

## Expected per vision vs Actual

- **Expected:** When `grantModelConfigured` is true (env vars present),
  `buildGrantLlmService` constructs an `LlmService` backed by a real
  `http.Client()` (or the user's configured base URL) so that the AgentLoop
  sends actual prompts to the ailab grant model and receives genuine
  tool-calling responses. Only the `grantModelConfigured == false` path uses
  `MockClient`.
- **Actual:** `buildGrantLlmService` unconditionally builds `MockClient`
  (line 78) for every test. The env-var presence toggles only the `model` and
  `apiKey` config fields, not the transport — so real API calls never occur.

## Code analysis

- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:57-58` —
  `grantModelConfigured` is computed but never consulted by
  `buildGrantLlmService`.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:73-114` —
  `buildGrantLlmService`: `http.Client client = MockClient(...)` is hardcoded;
  there is no branch that constructs a real `http.Client()` when
  `grantModelConfigured` is true.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:78` — the single
  assignment that makes all tests mock-only.
- `lib/core/services/llm/llm_chat_service.dart:135-144` — `LlmService` accepts an
  optional `httpClient`; when null it defaults to `http.Client()`, confirming a
  real client is supported but never supplied in the e2e path.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:110` — `httpClient:
  client` passes the mock unconditionally.

## Solidification criteria

When `STUDYKING_E2E_MODEL` + `OPENROUTER_API_KEY` are provided, the e2e suite
runs at least the teaching + mentor happy-path tests against the real ailab
grant model (real `http.Client`, real OpenRouter API calls) and records genuine
tool-call traces + token counts to the transcript artifact. The mock path is
used only for the offline CI run; a branch in `buildGrantLlmService` swaps the
`httpClient` based on `grantModelConfigured`. A test-log assertion or log line
proves a real HTTP request left the process when env vars are set.
